/// Persistence for the daily contrast decision (table `core_contrast_state`,
/// one row per child and calendar day). The ramp itself is pure
/// (`contrast_ramp.dart`); this store is what makes "at most one change a
/// day" hold across launches: the Session Shell asks for today's row and
/// computes a new one only when none exists.
library;

import 'dart:convert';

import '../store/database.dart';
import 'contrast_ramp.dart';

/// A stored decision: the state plus what it was computed under.
final class StoredContrastState {
  /// Creates a record.
  const StoredContrastState({
    required this.state,
    required this.evaluatedAt,
    required this.policyFingerprint,
  });

  /// The decision.
  final ContrastState state;

  /// When it was made (ISO-8601 UTC).
  final String evaluatedAt;

  /// `ContrastPolicy.fingerprint` of the policy it was computed under, so
  /// the next evaluation can set `policyChanged`.
  final String policyFingerprint;
}

/// Reads and writes `core_contrast_state`.
final class ContrastStateStore {
  /// Creates the store over [database].
  const ContrastStateStore(this.database);

  /// Backing database.
  final CoreDatabase database;

  /// The decision for [childId] on [date], or null.
  StoredContrastState? forDate(String childId, String date) {
    final rows = database.db.select(
        'SELECT json FROM core_contrast_state WHERE child_id = ? AND date = ?',
        [childId, date]);
    if (rows.isEmpty) return null;
    return _decode(rows.first['json'] as String);
  }

  /// The most recent decision for [childId] strictly before [date], or null.
  StoredContrastState? latestBefore(String childId, String date) {
    final rows = database.db.select(
        'SELECT json FROM core_contrast_state WHERE child_id = ? AND date < ? '
        'ORDER BY date DESC LIMIT 1',
        [childId, date]);
    if (rows.isEmpty) return null;
    return _decode(rows.first['json'] as String);
  }

  /// Saves [record] for [childId] on its state's date, replacing any row.
  void save(String childId, StoredContrastState record) {
    final json = <String, Object?>{
      ...record.state
          .toStoredJson(childId: childId, evaluatedAt: record.evaluatedAt),
      'policyFingerprint': record.policyFingerprint,
    };
    database.db.execute(
        'INSERT OR REPLACE INTO core_contrast_state(child_id, date, json) '
        'VALUES (?, ?, ?)',
        [childId, record.state.date, jsonEncode(json)]);
  }

  StoredContrastState _decode(String text) {
    final j = jsonDecode(text) as Map<String, Object?>;
    return StoredContrastState(
      state: ContrastState.fromJson(j),
      evaluatedAt: j['evaluatedAt']! as String,
      policyFingerprint: (j['policyFingerprint'] as String?) ?? '',
    );
  }
}
