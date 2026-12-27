/// Tests for CoreDatabase: pragmas, namespaced migrations, transactions,
/// append-only ledger triggers, and the settings store.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

void main() {
  late CoreDatabase db;

  setUp(() {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
  });

  tearDown(() => db.close());

  test('core migrations create every table of the data model', () {
    final names = db.db
        .select(
            "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name")
        .map((r) => r['name'] as String)
        .toList();
    for (final t in [
      'core_child_profile',
      'core_device_geometry',
      'core_prescription',
      'core_contrast_state',
      'core_session',
      'core_ledger_events',
      'core_daily_summary',
      'core_safety_pause',
      'core_settings',
      'core_feature_state',
    ]) {
      expect(names, contains(t));
    }
    expect(db.versionOf(coreNamespace), 1);
  });

  test('synchronous is FULL and foreign keys are on', () {
    expect(db.db.select('PRAGMA synchronous').first.columnAt(0), 2);
    expect(db.db.select('PRAGMA foreign_keys').first.columnAt(0), 1);
  });

  test('feature namespace migrations are independent and gap-checked', () {
    db.migrate([
      Migration('f_x', 1, (d) => d.execute('CREATE TABLE f_x_a (id INTEGER)')),
      Migration(
          'f_x', 2, (d) => d.execute('ALTER TABLE f_x_a ADD COLUMN b TEXT')),
    ]);
    expect(db.versionOf('f_x'), 2);
    expect(db.versionOf(coreNamespace), 1);
    // Re-running is idempotent.
    db.migrate([
      Migration('f_x', 1, (d) => throw StateError('must not run again')),
      Migration('f_x', 2, (d) => throw StateError('must not run again')),
    ]);
    expect(() => db.migrate([Migration('f_y', 2, (d) {})]), throwsStateError);
  });

  test('a failing migration rolls back and keeps the version', () {
    expect(
        () => db.migrate([
              Migration('f_z', 1, (d) {
                d.execute('CREATE TABLE f_z_a (id INTEGER)');
                throw StateError('boom');
              }),
            ]),
        throwsStateError);
    expect(db.versionOf('f_z'), 0);
    final tables =
        db.db.select("SELECT name FROM sqlite_master WHERE name = 'f_z_a'");
    expect(tables, isEmpty);
  });

  test('ledger rows cannot be updated or deleted', () {
    db.db.execute(
        "INSERT INTO core_ledger_events (seq, session_id, ts_wall, ts_mono, type, payload, prev_hash, hash) VALUES (1, NULL, 't', 0, 'AppForegrounded', '{}', 'a', 'b')");
    expect(
        () => db.db.execute(
            'UPDATE core_ledger_events SET type = ? WHERE seq = 1', ['x']),
        throwsA(anything));
    expect(() => db.db.execute('DELETE FROM core_ledger_events WHERE seq = 1'),
        throwsA(anything));
  });

  test('settings are namespaced', () async {
    final a = NamespacedStore(db, 'f_a');
    final b = NamespacedStore(db, 'f_b');
    await a.set('k', '1');
    expect(await a.get('k'), '1');
    expect(await b.get('k'), isNull);
    await a.remove('k');
    expect(await a.get('k'), isNull);
    expect(a.keys(), isEmpty);
  });
}
