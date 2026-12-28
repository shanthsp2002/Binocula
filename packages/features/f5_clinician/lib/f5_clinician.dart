/// Feature F5, Clinician Link: pairs the device with a clinician, receives
/// signed prescriptions, pushes the dose ledger and keeps the audit log
/// (design section 6, F5; requirements C1, C5, C6, S1, S3, S7, R4).
///
/// What it does:
/// - Pairing: a one-time code from the clinic redeems into an opaque link,
///   the clinician's signing key and a device token. The device signs what
///   it sends with its own key, kept in secure storage.
/// - Consent: nothing leaves the device until the parent grants consent,
///   and revoking it stops sync at once. Both are audited.
/// - Prescriptions: pulled from the portal, verified against the paired
///   clinician's key, stored, then announced with `PrescriptionUpdated`.
///   The Core verifies again before the dose changes. F5 provides the
///   `prescription` capability so the parent dashboard shows the signed one.
/// - Sync: ledger segments signed by the device until the portal holds the
///   head; daily summaries when consented; clinician notes pulled. Runs
///   after every session end and at once after an adverse-event report
///   (S3), with exponential backoff on failure.
/// - Follow-up: a daily reminder in the week before a follow-up, through
///   the Core scheduler. The Core's therapy gate pauses on an overdue one.
///
/// What it does not do: hold any image, name or address; sign
/// prescriptions; change a prescription on the device (S7); send anything
/// not named in `transport.dart`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';

import 'src/audit.dart';
import 'src/device_key.dart';
import 'src/pairing.dart';
import 'src/prescriptions.dart';
import 'src/sync.dart';
import 'src/transport.dart';

export 'src/audit.dart';
export 'src/device_key.dart';
export 'src/export_types.dart';
export 'src/pairing.dart';
export 'src/prescriptions.dart';
export 'src/sync.dart';
export 'src/transport.dart';

/// Storage schema version: 1 = key-value records `pairing`, `consent`,
/// `pushCursor`, `pullCursor`, `summariesThrough`, `lastSyncAt`,
/// `lastError`, `chainRejected`, `rx.*`, `note.*`, `notes`, `audit.*`.
const int f5SchemaVersion = 1;

/// Secret-store key of the portal bearer token.
const String deviceTokenSecret = 'deviceToken';

/// Days before a follow-up when the reminder starts.
const int followUpReminderDays = 7;

/// Feature-local id of the follow-up reminder.
const String followUpReminderId = 'followUp';

/// Hour of the follow-up reminder (the Core applies quiet hours).
const int followUpReminderHour = 18;

/// What Parent Settings shows for the clinician link.
final class ClinicianLinkStatus {
  /// Creates a status.
  const ClinicianLinkStatus({
    required this.paired,
    required this.clinicianDisplayName,
    required this.consentActive,
    required this.lastSyncAt,
    required this.lastError,
    required this.chainRejected,
    required this.prescriptionsReceived,
    required this.notes,
    required this.nextFollowUp,
  });

  /// Paired with a clinician.
  final bool paired;

  /// Who, when paired.
  final String? clinicianDisplayName;

  /// Consent in force on the current wording.
  final bool consentActive;

  /// Last successful sync (RFC 3339), or null.
  final String? lastSyncAt;

  /// Last failure classification, or null.
  final String? lastError;

  /// The portal found the ledger chain broken; sync is stopped.
  final bool chainRejected;

  /// Verified prescriptions on the device.
  final int prescriptionsReceived;

  /// Clinician notes, oldest first.
  final List<ClinicianNote> notes;

  /// Next follow-up date on the current prescription, or null.
  final String? nextFollowUp;
}

/// The feature.
final class F5ClinicianFeature implements Feature, SyncProvider {
  /// Creates the feature over [transport] (the app's pinned HTTPS client or
  /// a test portal). [childId] is the active child; [random] seeds the
  /// device key in tests.
  F5ClinicianFeature({
    required this.transport,
    required this.childId,
    Random? random,
  }) : _random = random;

  /// The portal.
  final PortalTransport transport;

  /// The active child.
  final String childId;

  final Random? _random;

  FeatureContext? _context;
  AuditLog? _audit;
  ReceivedPrescriptions? _prescriptions;
  DeviceKey? _deviceKey;
  PairingRecord? _pairing;
  ConsentRecord? _consent;
  final SyncEngine _engine = SyncEngine();
  Future<void> _inFlight = Future<void>.value();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f5_clinician',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Clinician Link',
        description:
            'Pairs the device with a clinician, receives signed prescriptions, syncs the dose ledger and manages follow-up schedules.',
        extensionPoints: {
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.eventPublish,
          ExtensionPoint.eventSubscribe,
          ExtensionPoint.dataExport,
          ExtensionPoint.scheduler,
        },
        publishes: {EventType.prescriptionUpdated},
        subscribes: {EventType.sessionEnded, EventType.adverseEventReported},
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.prescription, Capability.sync},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: true,
        declaresCamera: false,
        storesPersonalData: true,
        childFacing: false,
        schemaVersion: f5SchemaVersion,
      );

  /// Version 1 is key-value only; nothing to create.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _context = context;
    _audit = AuditLog(context.store, context.clock);
    _prescriptions = ReceivedPrescriptions(
      context.store,
      today: _today,
      trustedKey: _trustedKey,
    );
    registry.provide(Capability.prescription, _prescriptions!);
    registry.provide(Capability.sync, this);
    registry.on(EventType.sessionEnded, (_) => _syncSoon());
    registry.on(EventType.adverseEventReported, (_) => _syncSoon());
  }

  /// Loads stored state. The app calls it once after the Kernel has
  /// loaded features; everything else works without it but reports
  /// "not paired" until it runs.
  Future<void> restore() async {
    final store = _context!.store;
    final p = await store.get('pairing');
    _pairing = p == null
        ? null
        : PairingRecord.fromJson(
            (jsonDecode(p) as Map).cast<String, Object?>());
    final c = await store.get('consent');
    _consent = c == null
        ? null
        : ConsentRecord.fromJson(
            (jsonDecode(c) as Map).cast<String, Object?>());
    await _prescriptions!.load();
    await refreshFollowUpReminder();
  }

  // Pairing and consent (parent gate: the shell asks for the PIN first).

  /// Redeems [codeText] with the portal. Returns null on success, else a
  /// short reason for the parent: `badCode`, `badPairingCode`,
  /// `unreachable`, `alreadyPaired`, `protocol`.
  Future<String?> pair(String codeText) async {
    if (_pairing != null) return 'alreadyPaired';
    final code = PairingCode.parse(codeText);
    if (code == null) return 'badCode';
    final key = await _loadDeviceKey();
    final PairResponse r;
    try {
      r = await transport.pair(code.normalized, key.publicKeyBase64);
    } on PortalException catch (e) {
      _context!.logger.warn('pairing failed',
          fields: <String, Object?>{'error': e.failure.name});
      return e.failure.name;
    }
    if (base64Decode(r.clinicianPublicKey).length != 32) return 'protocol';
    _pairing = PairingRecord(
      pairingId: r.pairingId,
      clinicianKeyId: r.clinicianKeyId,
      clinicianPublicKey: r.clinicianPublicKey,
      clinicianDisplayName: r.clinicianDisplayName,
      deviceKeyId: r.deviceKeyId,
      pairedAt: _nowText(),
    );
    await _context!.secrets.write(deviceTokenSecret, r.deviceToken);
    await _context!.store.set('pairing', _pairing!.encode());
    await _audit!.record('paired', <String, Object?>{
      'pairingId': r.pairingId,
      'clinicianKeyId': r.clinicianKeyId
    });
    return null;
  }

  /// Records the parent's consent on the current wording.
  Future<void> grantConsent({required bool shareDailySummaries}) async {
    _consent = ConsentRecord(
      textVersion: consentTextVersion,
      grantedAt: _nowText(),
      shareLedger: true,
      shareDailySummaries: shareDailySummaries,
    );
    await _context!.store.set('consent', _consent!.encode());
    await _audit!.record('consentGranted', <String, Object?>{
      'textVersion': consentTextVersion,
      'shareDailySummaries': shareDailySummaries
    });
  }

  /// Revokes consent: sync stops at once; what was sent stays with the
  /// clinician under the clinic's own obligations.
  Future<void> revokeConsent() async {
    if (_consent == null) return;
    _consent = _consent!.revoke(_nowText());
    await _context!.store.set('consent', _consent!.encode());
    await _audit!.record('consentRevoked');
  }

  /// Ends the pairing: tells the portal, forgets the token, the pairing
  /// and the device key. Verified prescriptions stay; they are the
  /// treatment in force until a new clinician replaces them.
  Future<void> unpair() async {
    final token = await _context!.secrets.read(deviceTokenSecret);
    if (token != null) {
      try {
        await transport.unpair(token);
      } on PortalException catch (e) {
        _context!.logger.warn('portal unpair failed; forgetting locally',
            fields: <String, Object?>{'error': e.failure.name});
      }
    }
    await _context!.secrets.delete(deviceTokenSecret);
    await DeviceKey.forget(_context!.secrets);
    await _context!.store.remove('pairing');
    await _context!.store.remove('chainRejected');
    _pairing = null;
    _deviceKey = null;
    await _audit!.record('unpaired');
  }

  // Sync.

  @override
  bool get canSync => _pairing != null && (_consent?.active ?? false);

  @override
  Future<SyncResult> syncNow() async {
    final completer = Completer<SyncResult>();
    _inFlight = _inFlight.then((_) async {
      try {
        completer.complete(await _sync());
      } on Object catch (e, s) {
        // Never let a sync fault escape into the Kernel's handler or hang a
        // caller: report it and move on.
        _context?.logger.error('sync faulted', error: e, stackTrace: s);
        completer.complete(const SyncResult(
            ok: false, pushedRows: 0, receivedItems: 0, error: 'internal'));
      }
    });
    return completer.future;
  }

  /// Clears the backoff and syncs (the parent's button).
  Future<SyncResult> syncNowFromParent() {
    _engine.resetBackoff();
    return syncNow();
  }

  /// Completes when every sync queued so far has finished.
  Future<void> settle() => _inFlight;

  /// Consecutive sync failures.
  int get syncFailures => _engine.failures;

  void _syncSoon() {
    if (!canSync) return;
    unawaited(syncNow());
  }

  Future<SyncResult> _sync() async {
    if (_pairing == null) {
      return const SyncResult(
          ok: false, pushedRows: 0, receivedItems: 0, error: 'notPaired');
    }
    if (!(_consent?.active ?? false)) {
      return const SyncResult(
          ok: false, pushedRows: 0, receivedItems: 0, error: 'noConsent');
    }
    final LedgerExport ledger;
    final KitSecretStore secrets;
    try {
      ledger = _context!.ledgerExport;
      secrets = _context!.secrets;
    } on StateError {
      // The Kernel refuses both to a disabled feature (kill switch).
      return const SyncResult(
          ok: false, pushedRows: 0, receivedItems: 0, error: 'disabled');
    }
    final token = await secrets.read(deviceTokenSecret);
    if (token == null) {
      return const SyncResult(
          ok: false, pushedRows: 0, receivedItems: 0, error: 'notPaired');
    }
    final result = await _engine.run(SyncDeps(
      transport: transport,
      ledger: ledger,
      prescriptions: _prescriptions!,
      audit: _audit!,
      store: _context!.store,
      clock: _context!.clock,
      logger: _context!.logger,
      deviceKey: await _loadDeviceKey(),
      deviceKeyId: _pairing!.deviceKeyId,
      deviceToken: token,
      childId: childId,
      shareSummaries: _consent!.shareDailySummaries,
      onPrescription: _announcePrescription,
    ));
    if (result.error == PortalFailure.unauthorized.name) {
      // The portal no longer knows this device: drop the pairing locally
      // so the parent is asked to pair again rather than retried forever.
      await _context!.store.remove('pairing');
      await _context!.secrets.delete(deviceTokenSecret);
      _pairing = null;
      await _audit!.record('unpaired', <String, Object?>{'by': 'portal'});
    }
    if (result.receivedItems > 0) await refreshFollowUpReminder();
    return result;
  }

  Future<void> _announcePrescription(String id, String? previousId) async {
    _context!.publish(PrescriptionUpdatedEvent(
      prescriptionId: id,
      source: 'clinician',
      previousPrescriptionId: previousId,
    ));
  }

  // Follow-up reminder.

  /// Schedules the daily follow-up reminder when the next follow-up on the
  /// prescription in force is within [followUpReminderDays], and cancels it
  /// otherwise. Call daily (the app does, on foreground).
  Future<void> refreshFollowUpReminder() async {
    final next = nextFollowUp;
    final scheduler = _context!.scheduler;
    if (next == null) {
      await scheduler.cancel(followUpReminderId);
      return;
    }
    final days =
        DateTime.parse(next).difference(DateTime.parse(_today())).inDays;
    if (days < 0 || days > followUpReminderDays) {
      await scheduler.cancel(followUpReminderId);
      return;
    }
    await scheduler.scheduleDaily(ReminderRequest(
      id: followUpReminderId,
      hour: followUpReminderHour,
      minute: 0,
      title: 'Eye check-up coming up',
      body: days == 0
          ? 'The follow-up visit is today.'
          : 'The follow-up visit is in $days day${days == 1 ? '' : 's'}.',
    ));
  }

  /// The first follow-up on or after today on the prescription in force.
  String? get nextFollowUp {
    final d = _prescriptions!.inForce(_today());
    if (d == null) return null;
    final today = _today();
    final dates = (d['followUps']! as List)
        .cast<String>()
        .where((f) => f.compareTo(today) >= 0)
        .toList()
      ..sort();
    return dates.isEmpty ? null : dates.first;
  }

  // Settings slot.

  /// The status Parent Settings shows.
  Future<ClinicianLinkStatus> status() async {
    final store = _context!.store;
    final noteIds =
        (await store.get('notes'))?.split('\u0001') ?? const <String>[];
    final notes = <ClinicianNote>[];
    for (final id in noteIds.where((s) => s.isNotEmpty)) {
      final t = await store.get('note.$id');
      if (t != null) {
        notes.add(ClinicianNote.fromJson(
            (jsonDecode(t) as Map).cast<String, Object?>()));
      }
    }
    return ClinicianLinkStatus(
      paired: _pairing != null,
      clinicianDisplayName: _pairing?.clinicianDisplayName,
      consentActive: _consent?.active ?? false,
      lastSyncAt: await store.get('lastSyncAt'),
      lastError: await store.get('lastError'),
      chainRejected: await store.get('chainRejected') == 'true',
      prescriptionsReceived: _prescriptions!.documents.length,
      notes: notes,
      nextFollowUp: nextFollowUp,
    );
  }

  /// The audit log, oldest first.
  Future<List<AuditEntry>> auditEntries() => _audit!.entries();

  /// The verified prescriptions (the capability object).
  ReceivedPrescriptions get prescriptions => _prescriptions!;

  /// The pairing, when paired.
  PairingRecord? get pairing => _pairing;

  /// The consent record, when any.
  ConsentRecord? get consent => _consent;

  // Helpers.

  Future<DeviceKey> _loadDeviceKey() async =>
      _deviceKey ??= await DeviceKey.load(_context!.secrets, random: _random);

  Future<List<int>?> _trustedKey(String keyId) async {
    final p = _pairing;
    if (p == null || p.clinicianKeyId != keyId) return null;
    return base64Decode(p.clinicianPublicKey);
  }

  String _today() {
    final u = _context!.clock.now().toUtc();
    return '${u.year.toString().padLeft(4, '0')}-${u.month.toString().padLeft(2, '0')}-${u.day.toString().padLeft(2, '0')}';
  }

  String _nowText() => _context!.clock.now().toUtc().toIso8601String();

  @override
  Future<void> dispose() async {
    await _inFlight;
    await _prescriptions?.dispose();
  }
}
