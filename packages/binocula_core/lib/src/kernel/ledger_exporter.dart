/// Export access to the ledger for features with `dataExport` (KIT-1.0.md
/// section 4): segments of rows for sync, and the Core's daily summaries.
/// Every segment read is logged with the feature id and range, since this
/// is the path by which clinical data leaves the device.
library;

import 'package:binocula_kit/binocula_kit.dart';

import '../common/clock.dart';
import '../ledger/daily_summary.dart';
import '../ledger/hash_chain.dart';
import '../ledger/ledger.dart';
import '../security/key_store.dart';
import '../therapy/prescription_store.dart';
import 'kernel.dart';

/// Implements [LedgerExport] for one feature.
final class LedgerExporter implements LedgerExport {
  /// Creates an exporter for [featureId].
  LedgerExporter(
      this.ledger, this.prescriptions, this.clock, this.featureId, this.logger);

  /// The ledger.
  final Ledger ledger;

  /// Prescriptions, for the prescribed seconds in each summary.
  final PrescriptionStore prescriptions;

  /// Time source for `computedAt`.
  final KitClock clock;

  /// Who reads.
  final String featureId;

  /// Where reads are logged.
  final KernelLogger logger;

  @override
  Future<LedgerSegment> segmentAfter(int afterSeq, {int limit = 500}) async {
    await ledger.flush();
    final rows = ledger.eventsAfter(afterSeq, limit: limit);
    final head = ledger.head;
    final lastSeq = rows.isEmpty ? afterSeq : rows.last.seq;
    final lastHash = rows.isEmpty
        ? (afterSeq == 0
            ? genesisHash(ledger.installKeyFingerprint)
            : head.hash)
        : rows.last.hash;
    logger.info('ledger segment read', fields: <String, Object?>{
      'afterSeq': afterSeq,
      'rows': rows.length,
      'lastSeq': lastSeq
    });
    return LedgerSegment(
      installKeyFingerprint: ledger.installKeyFingerprint,
      rows: rows.map((r) => r.toJson()).toList(),
      firstSeq: rows.isEmpty ? 0 : rows.first.seq,
      lastSeq: lastSeq,
      lastHash: lastHash,
      headSeq: head.seq,
    );
  }

  @override
  Future<List<Map<String, Object?>>> dailySummaries(
      String childId, String fromDate, String toDate) async {
    await ledger.flush();
    final events = ledger.allEvents();
    final out = <Map<String, Object?>>[];
    var d = DateTime.parse(fromDate);
    final end = DateTime.parse(toDate);
    while (!d.isAfter(end)) {
      final date =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final rx = prescriptions.currentFor(childId, date);
      out.add(computeDailySummary(
              events: events,
              childId: childId,
              date: date,
              prescribedSeconds: rx?.prescribedSecondsPerDay ?? 0,
              computedAt: formatTimestamp(clock.now()))
          .toJson());
      d = d.add(const Duration(days: 1));
    }
    logger.info('daily summaries read', fields: <String, Object?>{
      'childId': childId,
      'from': fromDate,
      'to': toDate
    });
    return out;
  }
}

/// [KitSecretStore] over the Core [KeyStore], prefixed per feature so no
/// feature can read another's secrets or the Core's.
final class FeatureSecretStore implements KitSecretStore {
  /// Creates a store for [featureId].
  const FeatureSecretStore(this.keyStore, this.featureId);

  /// Platform secure storage.
  final KeyStore keyStore;

  /// Namespace.
  final String featureId;

  String _key(String key) => 'f_$featureId.$key';

  @override
  Future<String?> read(String key) => keyStore.read(_key(key));

  @override
  Future<void> write(String key, String value) =>
      keyStore.write(_key(key), value);

  @override
  Future<void> delete(String key) => keyStore.delete(_key(key));
}
