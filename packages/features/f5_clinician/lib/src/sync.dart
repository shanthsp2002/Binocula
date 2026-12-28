/// The sync engine: pushes signed ledger segments until the portal holds
/// the chain head, pushes daily summaries when consented, pulls signed
/// prescriptions and clinician notes, and backs off on failure.
///
/// Push is idempotent from a cursor the portal confirms, so a crash
/// between sending and acknowledging resends rows the portal already has
/// and the portal ignores them by `seq` and `hash`. A chain the portal
/// rejects stops pushing and raises a flag for both parent and clinician;
/// it never rewrites the ledger.
library;

import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';

import 'audit.dart';
import 'device_key.dart';
import 'prescriptions.dart';
import 'transport.dart';

/// Rows per pushed segment.
const int segmentRows = 500;

/// First backoff after a failure.
const Duration backoffBase = Duration(seconds: 30);

/// Longest backoff.
const Duration backoffMax = Duration(hours: 6);

/// A clinician's note to the parent, pulled from the portal.
final class ClinicianNote {
  /// Creates a note.
  const ClinicianNote({required this.id, required this.at, required this.text});

  /// Parses the item body.
  factory ClinicianNote.fromJson(Map<String, Object?> j) => ClinicianNote(
        id: j['id']! as String,
        at: j['at']! as String,
        text: j['text']! as String,
      );

  /// Portal id.
  final String id;

  /// When written (RFC 3339).
  final String at;

  /// The text (at most a few hundred characters; the UI truncates).
  final String text;

  /// JSON form.
  Map<String, Object?> toJson() =>
      <String, Object?>{'id': id, 'at': at, 'text': text};
}

/// What a sync needs from the feature.
final class SyncDeps {
  /// Creates the bundle.
  const SyncDeps({
    required this.transport,
    required this.ledger,
    required this.prescriptions,
    required this.audit,
    required this.store,
    required this.clock,
    required this.logger,
    required this.deviceKey,
    required this.deviceKeyId,
    required this.deviceToken,
    required this.childId,
    required this.shareSummaries,
    required this.onPrescription,
  });

  /// The portal.
  final PortalTransport transport;

  /// Ledger read access.
  final LedgerExport ledger;

  /// Where pulled prescriptions go.
  final ReceivedPrescriptions prescriptions;

  /// Audit log.
  final AuditLog audit;

  /// Feature store (cursors, notes, flags).
  final FeatureStore store;

  /// Time.
  final KitClock clock;

  /// Diagnostic log.
  final KitLogger logger;

  /// Signs segments.
  final DeviceKey deviceKey;

  /// The portal's id for the device key.
  final String deviceKeyId;

  /// Bearer token.
  final String deviceToken;

  /// The child whose summaries are pushed.
  final String childId;

  /// Consent to push daily summaries.
  final bool shareSummaries;

  /// Called with each newly stored prescription id and the id in force
  /// before it, so the feature can publish `PrescriptionUpdated`.
  final Future<void> Function(String id, String? previousId) onPrescription;
}

/// Runs sync rounds and keeps the backoff state.
final class SyncEngine {
  /// Creates an engine.
  SyncEngine();

  int _failures = 0;
  DateTime? _notBefore;

  /// Consecutive failures so far.
  int get failures => _failures;

  /// When the next attempt is allowed, or null when it is allowed now.
  DateTime? get notBefore => _notBefore;

  /// Clears the backoff (for a parent's explicit "sync now").
  void resetBackoff() {
    _failures = 0;
    _notBefore = null;
  }

  /// One round. Never throws.
  Future<SyncResult> run(SyncDeps d) async {
    final now = d.clock.now();
    if (_notBefore != null && now.isBefore(_notBefore!)) {
      return const SyncResult(
          ok: false, pushedRows: 0, receivedItems: 0, error: 'backoff');
    }
    if (await d.store.get('chainRejected') == 'true') {
      return const SyncResult(
          ok: false, pushedRows: 0, receivedItems: 0, error: 'chainRejected');
    }
    var pushed = 0;
    var received = 0;
    try {
      pushed = await _push(d);
      if (d.shareSummaries) await _pushSummaries(d);
      received = await _pull(d);
    } on PortalException catch (e) {
      return _fail(d, e.failure.name, e.detail, pushed, received);
    } on Object catch (e) {
      return _fail(d, 'protocol', e.toString(), pushed, received);
    }
    _failures = 0;
    _notBefore = null;
    await d.store.set('lastSyncAt', now.toUtc().toIso8601String());
    await d.store.remove('lastError');
    return SyncResult(ok: true, pushedRows: pushed, receivedItems: received);
  }

  Future<SyncResult> _fail(SyncDeps d, String error, String? detail, int pushed,
      int received) async {
    if (error == PortalFailure.chainRejected.name) {
      await d.store.set('chainRejected', 'true');
      await d.audit
          .record('chainRejected', <String, Object?>{'detail': detail});
      d.logger.warn('portal rejected the ledger chain',
          fields: <String, Object?>{'detail': detail});
    } else {
      _failures++;
      final wait = backoffBase * pow(2, min(_failures - 1, 12)).toInt();
      _notBefore = d.clock.now().add(wait > backoffMax ? backoffMax : wait);
      await d.audit.record('syncFailed',
          <String, Object?>{'error': error, 'failures': _failures});
      d.logger.warn('sync failed', fields: <String, Object?>{
        'error': error,
        'detail': detail,
        'failures': _failures
      });
    }
    await d.store.set('lastError', error);
    return SyncResult(
        ok: false, pushedRows: pushed, receivedItems: received, error: error);
  }

  Future<int> _push(SyncDeps d) async {
    var cursor = int.tryParse(await d.store.get('pushCursor') ?? '') ?? 0;
    var total = 0;
    while (true) {
      final segment = await d.ledger.segmentAfter(cursor, limit: segmentRows);
      if (segment.isEmpty) return total;
      final signed = await d.deviceKey.sign(segment.toJson(), d.deviceKeyId);
      final ack = await d.transport.pushSegment(d.deviceToken, signed);
      if (ack.acceptedThroughSeq < segment.lastSeq) {
        throw PortalException(PortalFailure.protocol,
            'portal accepted through ${ack.acceptedThroughSeq}, segment ended at ${segment.lastSeq}');
      }
      cursor = segment.lastSeq;
      total += segment.rows.length;
      await d.store.set('pushCursor', cursor.toString());
      await d.audit.record('segmentPushed', <String, Object?>{
        'firstSeq': segment.firstSeq,
        'lastSeq': segment.lastSeq,
        'rows': segment.rows.length
      });
    }
  }

  Future<void> _pushSummaries(SyncDeps d) async {
    final today = _date(d.clock.now());
    final from = await d.store.get('summariesThrough');
    // The first push covers the last 14 days; later ones everything since.
    final start =
        from ?? _date(d.clock.now().subtract(const Duration(days: 14)));
    if (start.compareTo(today) > 0) return;
    final rows = await d.ledger.dailySummaries(d.childId, start, today);
    if (rows.isEmpty) return;
    await d.transport.pushSummaries(d.deviceToken, rows);
    // Today may still change, so it is sent again tomorrow.
    await d.store.set('summariesThrough', today);
    await d.audit.record('summariesPushed',
        <String, Object?>{'from': start, 'to': today, 'days': rows.length});
  }

  Future<int> _pull(SyncDeps d) async {
    final cursor = await d.store.get('pullCursor') ?? '';
    final response = await d.transport.pull(d.deviceToken, cursor);
    var count = 0;
    for (final item in response.items) {
      count++;
      switch (item.kind) {
        case 'prescription':
          final before = d.prescriptions.inForce(_date(d.clock.now()));
          final refusal = await d.prescriptions.receive(item.body);
          final id = item.body['id'];
          if (refusal == null) {
            await d.audit.record('prescriptionReceived',
                <String, Object?>{'id': id, 'signedBy': item.body['signedBy']});
            await d.onPrescription(id! as String, before?['id'] as String?);
          } else if (refusal != PrescriptionRefusal.duplicate) {
            await d.audit.record('prescriptionRefused',
                <String, Object?>{'id': id, 'reason': refusal.name});
            d.logger.warn('prescription refused',
                fields: <String, Object?>{'id': id, 'reason': refusal.name});
          }
        case 'note':
          final note = ClinicianNote.fromJson(item.body);
          final existing = await d.store.get('notes');
          final list = existing == null ? <String>[] : existing.split('\u0001');
          if (!list.contains(note.id)) {
            list.add(note.id);
            await d.store.set('note.${note.id}', canonicalJson(note.toJson()));
            await d.store.set('notes', list.join('\u0001'));
          }
        default:
          d.logger.warn('unknown portal item',
              fields: <String, Object?>{'kind': item.kind});
      }
    }
    await d.store.set('pullCursor', response.cursor);
    return count;
  }

  static String _date(DateTime t) {
    final u = t.toUtc();
    return '${u.year.toString().padLeft(4, '0')}-${u.month.toString().padLeft(2, '0')}-${u.day.toString().padLeft(2, '0')}';
  }
}
