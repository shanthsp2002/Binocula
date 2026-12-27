/// Prescription storage and the Core's default `prescription` capability.
///
/// [PrescriptionStore] keeps prescriptions in `core_prescription` and finds
/// the one in force for a child on a date. [LocalPrescriptionProvider] is the
/// Core default for the `prescription` capability (KIT-1.0.md section 6):
/// it hands features a [PrescriptionSummary] (dose and follow-up fields
/// only) and emits a change whenever a prescription is saved. Saving also
/// publishes `PrescriptionUpdated` through the Kernel when one is attached.
library;

import 'dart:async';
import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

import '../ledger/json_util.dart';
import '../ledger/ledger.dart';
import '../store/database.dart';
import '../store/settings_store.dart';
import 'prescription.dart';

/// Reads and writes `core_prescription`.
final class PrescriptionStore {
  /// Creates a store.
  const PrescriptionStore(this.database);

  /// The database.
  final CoreDatabase database;

  /// Inserts or replaces [p].
  void save(Prescription p) {
    database.db.execute(
      'INSERT OR REPLACE INTO core_prescription (id, child_id, json, source, signed_by, valid_from, valid_to) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        p.id,
        p.childId,
        jsonEncode(p.toJson()),
        p.source,
        p.signedBy,
        p.validFrom,
        p.validTo
      ],
    );
  }

  /// The prescription with [id], or null.
  Prescription? byId(String id) {
    final rows = database.db
        .select('SELECT json FROM core_prescription WHERE id = ?', [id]);
    return rows.isEmpty
        ? null
        : Prescription.fromJson(jsonDecodeMap(rows.first['json'] as String));
  }

  /// The prescription in force for [childId] on [today]: the latest
  /// `validFrom` not after today whose `validTo` is null or not before today.
  Prescription? currentFor(String childId, String today) {
    final rows = database.db.select(
      'SELECT json FROM core_prescription WHERE child_id = ? AND valid_from <= ? AND (valid_to IS NULL OR valid_to >= ?) ORDER BY valid_from DESC LIMIT 1',
      [childId, today, today],
    );
    return rows.isEmpty
        ? null
        : Prescription.fromJson(jsonDecodeMap(rows.first['json'] as String));
  }
}

/// The summary a prescription exposes to features.
PrescriptionSummary summaryOf(Prescription p) => PrescriptionSummary(
      id: p.id,
      childId: p.childId,
      source: p.source,
      validFrom: p.validFrom,
      validTo: p.validTo,
      dailyMinutes: p.dailyMinutes,
      daysPerWeek: p.daysPerWeek,
      courseWeeks: p.courseWeeks,
      followUps: p.followUps,
      followUpGraceDays: p.followUpGraceDays,
      clinicianLocked: p.clinicianLocked,
    );

/// Core default for the `prescription` capability.
final class LocalPrescriptionProvider implements PrescriptionProvider {
  /// Creates a provider for [childId], reading dates from [today].
  LocalPrescriptionProvider(this.store, this.settings,
      {required this.childId, required this.today, this.sink});

  /// Storage.
  final PrescriptionStore store;

  /// Core settings, for acknowledgements (`prescription.acknowledged.<id>`).
  final NamespacedStore settings;

  /// The child.
  final String childId;

  /// Today's date as `YYYY-MM-DD`.
  final String Function() today;

  /// Where `PrescriptionUpdated` goes, if attached.
  EventSink? sink;

  final StreamController<PrescriptionSummary> _changes =
      StreamController<PrescriptionSummary>.broadcast();

  /// The prescription in force, full form (Core use).
  Prescription? get currentPrescription => store.currentFor(childId, today());

  @override
  PrescriptionSummary? get current {
    final p = currentPrescription;
    return p == null ? null : summaryOf(p);
  }

  @override
  Stream<PrescriptionSummary> get changes => _changes.stream;

  @override
  Future<void> acknowledge(String id) =>
      settings.set('prescription.acknowledged.$id', today());

  /// True once the parent has acknowledged [id].
  bool isAcknowledged(String id) =>
      settings.getSync('prescription.acknowledged.$id') != null;

  /// Saves [p], publishes `PrescriptionUpdated` and notifies listeners if
  /// [p] is now the prescription in force.
  void save(Prescription p) {
    final previous = currentPrescription;
    store.save(p);
    sink?.record(EventType.prescriptionUpdated, <String, Object?>{
      'prescriptionId': p.id,
      if (previous != null && previous.id != p.id)
        'previousPrescriptionId': previous.id,
      'source': p.source,
    });
    final now = currentPrescription;
    if (now != null) _changes.add(summaryOf(now));
  }

  /// Closes the change stream.
  Future<void> dispose() => _changes.close();
}
