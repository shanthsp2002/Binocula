/// Ledger behaviour: append and flush, head mirroring, integrity detection
/// (deleted database, truncated rows, edited payload), crash recovery query,
/// and schema validity of stored rows.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';
const String sid = '7a2d1d3e-0000-4000-8000-00000000abcd';

Map<String, Object?> started() => {
      'childId': 'c0ffee00-0000-4000-8000-000000000001',
      'prescriptionId': '7a2d1d3e-0000-4000-8000-00000000aaaa',
      'deviceId': 'dev_3f9a1c',
      'displayMode': 'anaglyph',
      'plannedMinutes': 20,
      'fellowContrastPercent': 20,
      'pxPerDeg': 103.76,
      'distanceCm': 35.0,
      'distanceSource': 'profileDefault',
    };

Map<String, Object?> tick(int seq, {bool? attentive}) => {
      'seq': seq,
      'playbackPositionMs': 1000 * (seq + 1),
      'contrastPercent': 20,
      'maskSeed': 918273645,
      'attentive': attentive,
    };

void main() {
  late CoreDatabase db;
  late InMemoryKeyStore keys;
  late FakeClock clock;
  late Ledger ledger;

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    keys = InMemoryKeyStore();
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 120000);
    ledger = Ledger(db, keys, clock, installKeyFingerprint: fp);
    await ledger.open();
  });

  tearDown(() => db.close());

  test('append buffers, flush commits, head is mirrored', () async {
    expect(ledger.integrityAtOpen, LedgerIntegrity.ok);
    expect(ledger.head.seq, 0);
    ledger.append(EventType.sessionStarted, started(), sessionId: sid);
    clock.advance(const Duration(seconds: 1));
    ledger.append(EventType.sessionTick, tick(0), sessionId: sid);
    expect(ledger.pending, 2);
    expect(ledger.allEvents(), isEmpty, reason: 'nothing committed yet');
    expect(await ledger.flush(), 2);
    expect(ledger.pending, 0);
    final rows = ledger.allEvents();
    expect(rows.length, 2);
    expect(rows[0].prevHash, genesisHash(fp));
    expect(rows[1].prevHash, rows[0].hash);
    expect(keys.snapshot()[KeyStoreKeys.ledgerHead], '2:${rows[1].hash}');
    expect(ledger.verify().integrity, LedgerIntegrity.ok);
  });

  test('stored rows validate against ledger_event.schema.json', () async {
    ledger.append(EventType.sessionStarted, started(), sessionId: sid);
    ledger.append(EventType.sessionTick, tick(0), sessionId: sid);
    ledger.append(
        EventType.sessionPaused, {'cause': 'child', 'playbackPositionMs': 2000},
        sessionId: sid);
    ledger.append(EventType.appBackgrounded, {});
    await ledger.flush();
    for (final r in ledger.allEvents()) {
      expect(
          SpecSchemas.instance.validate('ledger_event.schema.json', r.toJson()),
          isEmpty,
          reason: 'row ${r.seq}');
    }
  });

  test('reopening with a matching mirror is ok', () async {
    ledger.append(EventType.appForegrounded, {});
    await ledger.flush();
    final again = Ledger(db, keys, clock, installKeyFingerprint: fp);
    await again.open();
    expect(again.integrityAtOpen, LedgerIntegrity.ok);
    expect(again.head.seq, 1);
  });

  test('a replaced (empty) database is detected as behind the mirror',
      () async {
    ledger.append(EventType.appForegrounded, {});
    await ledger.flush();
    final fresh = CoreDatabase.open(':memory:', migrations: coreMigrations);
    final again = Ledger(fresh, keys, clock, installKeyFingerprint: fp);
    await again.open();
    expect(again.integrityAtOpen, LedgerIntegrity.behindMirror);
    fresh.close();
  });

  test('a lost mirror write is repaired as ahead of mirror', () async {
    ledger.append(EventType.appForegrounded, {});
    await ledger.flush();
    await keys.delete(KeyStoreKeys.ledgerHead);
    final again = Ledger(db, keys, clock, installKeyFingerprint: fp);
    await again.open();
    expect(again.integrityAtOpen, LedgerIntegrity.aheadOfMirror);
    expect(keys.snapshot()[KeyStoreKeys.ledgerHead], startsWith('1:'));
  });

  test('an edited payload breaks the chain at that row', () async {
    for (var i = 0; i < 5; i++) {
      ledger.append(EventType.appForegrounded, {'n': i});
    }
    await ledger.flush();
    // Bypass the append-only triggers the way an attacker with the file would.
    db.db.execute('DROP TRIGGER core_ledger_no_update');
    db.db.execute(
        "UPDATE core_ledger_events SET payload = '{\"n\":99}' WHERE seq = 3");
    final report = ledger.verify();
    expect(report.integrity, LedgerIntegrity.chainBroken);
    expect(report.firstBadSeq, 3);
    expect(report.rowsChecked, 2);
  });

  test('a removed row breaks the chain', () async {
    for (var i = 0; i < 3; i++) {
      ledger.append(EventType.appForegrounded, {'n': i});
    }
    await ledger.flush();
    db.db.execute('DROP TRIGGER core_ledger_no_delete');
    db.db.execute('DELETE FROM core_ledger_events WHERE seq = 2');
    expect(ledger.verify().firstBadSeq, 3);
  });

  test('openSessionId finds a session without SessionEnded', () async {
    expect(ledger.openSessionId(), isNull);
    ledger.append(EventType.sessionStarted, started(), sessionId: sid);
    ledger.append(EventType.sessionTick, tick(0), sessionId: sid);
    await ledger.flush();
    expect(ledger.openSessionId(), sid);
    ledger.append(
        EventType.sessionEnded,
        {
          'endReason': 'completed',
          'elapsedSeconds': 1,
          'attentiveSeconds': 1,
          'pausedSeconds': 0,
          'pauseCount': 0
        },
        sessionId: sid);
    await ledger.flush();
    expect(ledger.openSessionId(), isNull);
    expect(ledger.eventsForSession(sid).length, 3);
    expect(ledger.eventsAfter(2).map((e) => e.seq), [3]);
  });

  test('append before open throws', () {
    final unopened = Ledger(db, keys, clock, installKeyFingerprint: fp);
    expect(
        () => unopened.append(EventType.appForegrounded, {}), throwsStateError);
  });
}
