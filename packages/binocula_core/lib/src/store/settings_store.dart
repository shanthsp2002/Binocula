/// Namespaced key-value settings over `core_settings`, and the
/// [FeatureStore] the Kernel hands to each feature.
///
/// A feature receives a [NamespacedStore] bound to its own namespace and
/// cannot name another one; the Core uses the `core` namespace for its own
/// settings (parent gate, flags, chain head mirror fallback and so on).
library;

import 'package:binocula_kit/binocula_kit.dart';

import 'database.dart';

/// Key-value settings for exactly one namespace.
final class NamespacedStore implements FeatureStore {
  /// Creates a store bound to [namespace] on [database].
  NamespacedStore(this.database, this.namespace);

  /// The shared database.
  final CoreDatabase database;

  /// `core` or `f_<featureId>`.
  final String namespace;

  @override
  Future<String?> get(String key) async => getSync(key);

  /// Synchronous read used inside Core transactions.
  String? getSync(String key) {
    final rows = database.db.select(
        'SELECT value FROM core_settings WHERE namespace = ? AND key = ?',
        [namespace, key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  @override
  Future<void> set(String key, String value) async => setSync(key, value);

  /// Synchronous write used inside Core transactions.
  void setSync(String key, String value) {
    database.db.execute(
        'INSERT OR REPLACE INTO core_settings (namespace, key, value) VALUES (?, ?, ?)',
        [namespace, key, value]);
  }

  @override
  Future<void> remove(String key) async {
    database.db.execute(
        'DELETE FROM core_settings WHERE namespace = ? AND key = ?',
        [namespace, key]);
  }

  /// All keys in this namespace, for export and diagnostics.
  List<String> keys() => database.db
      .select('SELECT key FROM core_settings WHERE namespace = ? ORDER BY key',
          [namespace])
      .map((r) => r['key'] as String)
      .toList();
}
