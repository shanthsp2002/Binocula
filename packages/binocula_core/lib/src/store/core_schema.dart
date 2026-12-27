/// The Core's own tables (design section 7) as versioned migrations.
///
/// Version 1 creates every table of the data model. Later versions must only
/// add; a column is never removed in place, because the ledger must stay
/// readable by every later build.
library;

import 'package:sqlite3/sqlite3.dart';

import 'database.dart';

/// Namespace of the Core's tables.
const String coreNamespace = 'core';

/// Core migrations in order. Pass to [CoreDatabase.open].
final List<Migration> coreMigrations = <Migration>[
  const Migration(coreNamespace, 1, _v1),
];

void _v1(Database db) {
  db.execute('''
    CREATE TABLE core_child_profile (
      id TEXT PRIMARY KEY,
      json TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT
    )''');
  db.execute('''
    CREATE TABLE core_device_geometry (
      device_id TEXT PRIMARY KEY,
      json TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )''');
  db.execute('''
    CREATE TABLE core_prescription (
      id TEXT PRIMARY KEY,
      child_id TEXT NOT NULL REFERENCES core_child_profile(id),
      json TEXT NOT NULL,
      source TEXT NOT NULL,
      signed_by TEXT,
      valid_from TEXT NOT NULL,
      valid_to TEXT
    )''');
  db.execute(
      'CREATE INDEX core_prescription_child ON core_prescription(child_id, valid_from)');
  db.execute('''
    CREATE TABLE core_contrast_state (
      child_id TEXT NOT NULL REFERENCES core_child_profile(id),
      date TEXT NOT NULL,
      json TEXT NOT NULL,
      PRIMARY KEY (child_id, date)
    )''');
  db.execute('''
    CREATE TABLE core_session (
      id TEXT PRIMARY KEY,
      child_id TEXT NOT NULL REFERENCES core_child_profile(id),
      json TEXT NOT NULL,
      started_at TEXT NOT NULL,
      ended_at TEXT,
      state TEXT NOT NULL
    )''');
  db.execute(
      'CREATE INDEX core_session_child ON core_session(child_id, started_at)');
  db.execute(
      'CREATE INDEX core_session_open ON core_session(state) WHERE ended_at IS NULL');
  db.execute('''
    CREATE TABLE core_ledger_events (
      seq INTEGER PRIMARY KEY,
      session_id TEXT,
      ts_wall TEXT NOT NULL,
      ts_mono INTEGER NOT NULL,
      type TEXT NOT NULL,
      payload TEXT NOT NULL,
      prev_hash TEXT NOT NULL,
      hash TEXT NOT NULL UNIQUE,
      source TEXT NOT NULL DEFAULT 'core'
    )''');
  db.execute(
      'CREATE INDEX core_ledger_session ON core_ledger_events(session_id, seq)');
  // Append-only: no row of the ledger may ever be changed or removed.
  db.execute('''
    CREATE TRIGGER core_ledger_no_update BEFORE UPDATE ON core_ledger_events
    BEGIN SELECT RAISE(ABORT, 'ledger is append-only'); END''');
  db.execute('''
    CREATE TRIGGER core_ledger_no_delete BEFORE DELETE ON core_ledger_events
    BEGIN SELECT RAISE(ABORT, 'ledger is append-only'); END''');
  db.execute('''
    CREATE TABLE core_daily_summary (
      child_id TEXT NOT NULL REFERENCES core_child_profile(id),
      date TEXT NOT NULL,
      json TEXT NOT NULL,
      computed_at TEXT NOT NULL,
      last_ledger_seq INTEGER NOT NULL,
      PRIMARY KEY (child_id, date)
    )''');
  db.execute('''
    CREATE TABLE core_safety_pause (
      id TEXT PRIMARY KEY,
      child_id TEXT NOT NULL REFERENCES core_child_profile(id),
      json TEXT NOT NULL,
      raised_at TEXT NOT NULL,
      cleared_at TEXT
    )''');
  db.execute('''
    CREATE TABLE core_settings (
      namespace TEXT NOT NULL,
      key TEXT NOT NULL,
      value TEXT NOT NULL,
      PRIMARY KEY (namespace, key)
    )''');
  db.execute('''
    CREATE TABLE core_feature_state (
      feature_id TEXT PRIMARY KEY,
      enabled INTEGER NOT NULL,
      version TEXT NOT NULL,
      last_error TEXT,
      updated_at TEXT NOT NULL
    )''');
}
