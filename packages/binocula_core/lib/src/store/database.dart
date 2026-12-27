/// The Core's SQLite database: opening, pragmas, namespaced migrations.
///
/// Design section 5.7. The Core uses the `sqlite3` package (plain Dart FFI)
/// so that every store and ledger test runs without Flutter. On device the
/// app links a SQLCipher build of SQLite and passes the install key; here the
/// key is optional so tests can run on the system library.
///
/// Namespaces: Core tables are `core_*`; feature tables are `f_<id>_*`. Each
/// namespace has its own version row in `core_schema_versions` and its own
/// ordered list of [Migration]s, so a feature's schema never collides with
/// another's and a feature can be removed without touching Core tables.
library;

import 'package:sqlite3/sqlite3.dart';

/// One schema change for one namespace. Migrations are applied in version
/// order inside a transaction; a throw rolls back and leaves the version row
/// unchanged.
final class Migration {
  /// Creates a migration that brings [namespace] to [version].
  const Migration(this.namespace, this.version, this.apply);

  /// `core` or a feature's storage namespace (`f_<id>`).
  final String namespace;

  /// Target version, starting at 1 and increasing by one per migration.
  final int version;

  /// Runs the DDL and data changes.
  final void Function(Database db) apply;
}

/// Thrown when the database cannot be opened in the required mode, for
/// example when a key is given but the linked SQLite has no cipher.
final class StoreOpenException implements Exception {
  /// Creates the exception with a human-readable [message].
  const StoreOpenException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'StoreOpenException: $message';
}

/// Opens and owns the Core database.
final class CoreDatabase {
  CoreDatabase._(this.db, this.path);

  /// The underlying connection. Modules use it directly; features never see it.
  final Database db;

  /// File path, or `:memory:` for an in-memory database.
  final String path;

  /// Opens (creating if needed) the database at [path], applies the pragmas
  /// the design requires, and runs [migrations] grouped by namespace.
  ///
  /// [encryptionKey], when given, is applied with `PRAGMA key` and must be
  /// supported by the linked library; otherwise [StoreOpenException] is
  /// thrown rather than silently writing plaintext. Pass null only in tests.
  ///
  /// Pragmas: WAL journal for concurrent reads, `synchronous=FULL` so a
  /// committed ledger transaction survives power loss (design section 5.6),
  /// foreign keys on.
  static CoreDatabase open(
    String path, {
    String? encryptionKey,
    List<Migration> migrations = const <Migration>[],
  }) {
    final db = path == ':memory:' ? sqlite3.openInMemory() : sqlite3.open(path);
    try {
      if (encryptionKey != null) {
        db.execute("PRAGMA key = '${encryptionKey.replaceAll("'", "''")}'");
        final cipher = db.select('PRAGMA cipher_version');
        if (cipher.isEmpty) {
          throw const StoreOpenException(
              'an encryption key was given but the linked SQLite has no cipher');
        }
      }
      if (path != ':memory:') {
        db.execute('PRAGMA journal_mode = WAL');
      }
      db.execute('PRAGMA synchronous = FULL');
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('''
        CREATE TABLE IF NOT EXISTS core_schema_versions (
          namespace TEXT PRIMARY KEY,
          version INTEGER NOT NULL
        )''');
      final core = CoreDatabase._(db, path);
      core.migrate(migrations);
      return core;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  /// Current schema version of [namespace], 0 if it has none.
  int versionOf(String namespace) {
    final rows = db.select(
        'SELECT version FROM core_schema_versions WHERE namespace = ?',
        [namespace]);
    return rows.isEmpty ? 0 : rows.first['version'] as int;
  }

  /// Applies every migration whose version is above the namespace's current
  /// version, in version order, each in its own transaction.
  ///
  /// Throws [StateError] if the versions of a namespace are not consecutive
  /// from 1, because a gap would make a later install diverge.
  void migrate(List<Migration> migrations) {
    final byNamespace = <String, List<Migration>>{};
    for (final m in migrations) {
      byNamespace.putIfAbsent(m.namespace, () => <Migration>[]).add(m);
    }
    for (final entry in byNamespace.entries) {
      final list = entry.value..sort((a, b) => a.version.compareTo(b.version));
      for (var i = 0; i < list.length; i++) {
        if (list[i].version != i + 1) {
          throw StateError(
              'migrations for ${entry.key} must be numbered 1..n without gaps');
        }
      }
      var current = versionOf(entry.key);
      for (final m in list.where((m) => m.version > current)) {
        transaction(() {
          m.apply(db);
          db.execute(
              'INSERT OR REPLACE INTO core_schema_versions (namespace, version) VALUES (?, ?)',
              [m.namespace, m.version]);
        });
        current = m.version;
      }
    }
  }

  /// Runs [body] inside `BEGIN IMMEDIATE ... COMMIT`, rolling back on any
  /// throw. Returns the body's result. Not re-entrant.
  T transaction<T>(T Function() body) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = body();
      db.execute('COMMIT');
      return result;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Closes the connection. The object must not be used afterwards.
  void close() => db.close();
}
