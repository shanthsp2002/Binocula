/// Persisted enable/disable state of each feature (`core_feature_state`).
///
/// The Kernel records why a feature is disabled so Parent Settings and the
/// gate report can show it, and so a kill-switch (`enabled = 0` set by the
/// parent or by a remote flag through F6) survives restarts.
library;

import '../store/database.dart';

/// Why a feature is not running. Stored as text in `last_error`.
enum DisableReason {
  /// The parent or a flag switched it off.
  killSwitch,

  /// The manifest failed schema validation.
  invalidManifest,

  /// The manifest's Kit range excludes the running Kit.
  kitIncompatible,

  /// `migrate` threw.
  migrateFailed,

  /// `register` threw.
  registerFailed,

  /// `register` used an undeclared extension point, event, stage or
  /// capability.
  undeclaredExtension,

  /// A required capability has no provider.
  unmetCapability,

  /// Two features provide the same capability; the later one is disabled.
  duplicateCapability,

  /// Three event handlers exceeded 500 ms in one launch.
  watchdog,

  /// A handler threw at runtime more than the allowed number of times.
  handlerFailed,
}

/// One row of `core_feature_state`.
final class FeatureStateRow {
  /// Creates a row.
  const FeatureStateRow({
    required this.featureId,
    required this.enabled,
    required this.version,
    required this.lastError,
    required this.updatedAt,
  });

  /// Feature id.
  final String featureId;

  /// False if the parent or a flag switched it off, or the Kernel disabled it.
  final bool enabled;

  /// Version last seen.
  final String version;

  /// `<reason>: <detail>` or null.
  final String? lastError;

  /// ISO timestamp of the last change.
  final String updatedAt;
}

/// Reads and writes `core_feature_state`.
final class FeatureStateStore {
  /// Creates a store on [database].
  const FeatureStateStore(this.database);

  /// The database.
  final CoreDatabase database;

  /// Reads one row, or null if the feature has never been seen.
  FeatureStateRow? read(String featureId) {
    final rows = database.db.select(
        'SELECT * FROM core_feature_state WHERE feature_id = ?', [featureId]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return FeatureStateRow(
      featureId: r['feature_id'] as String,
      enabled: (r['enabled'] as int) != 0,
      version: r['version'] as String,
      lastError: r['last_error'] as String?,
      updatedAt: r['updated_at'] as String,
    );
  }

  /// All rows, ordered by feature id.
  List<FeatureStateRow> readAll() => database.db
      .select('SELECT feature_id FROM core_feature_state ORDER BY feature_id')
      .map((r) => read(r['feature_id'] as String)!)
      .toList();

  /// Writes a row (insert or replace).
  void write({
    required String featureId,
    required bool enabled,
    required String version,
    required String? lastError,
    required String updatedAt,
  }) {
    database.db.execute(
      'INSERT OR REPLACE INTO core_feature_state '
      '(feature_id, enabled, version, last_error, updated_at) VALUES (?, ?, ?, ?, ?)',
      [featureId, enabled ? 1 : 0, version, lastError, updatedAt],
    );
  }

  /// Sets the parent or flag kill-switch. `enabled = true` clears any
  /// Kernel-recorded error so the feature is tried again at next launch.
  void setKillSwitch(String featureId,
          {required bool enabled,
          required String version,
          required String updatedAt}) =>
      write(
        featureId: featureId,
        enabled: enabled,
        version: version,
        lastError:
            enabled ? null : '${DisableReason.killSwitch.name}: switched off',
        updatedAt: updatedAt,
      );
}
