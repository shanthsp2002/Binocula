/// Daily summary derivation from ledger rows, checked against the schema.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';
const String child = 'c0ffee00-0000-4000-8000-000000000001';
const String otherChild = 'c0ffee00-0000-4000-8000-000000000002';
const String s1 = '7a2d1d3e-0000-4000-8000-000000000001';
const String s2 = '7a2d1d3e-0000-4000-8000-000000000002';
const String s3 = '7a2d1d3e-0000-4000-8000-000000000003';

Map<String, Object?> started(String childId) => {
      'childId': childId,
      'prescriptionId': '7a2d1d3e-0000-4000-8000-00000000aaaa',
      'deviceId': 'dev_3f9a1c',
      'displayMode': 'anaglyph',
      'plannedMinutes': 20,
      'fellowContrastPercent': 20,
      'pxPerDeg': 103.76,
      'distanceCm': 35.0,
      'distanceSource': 'profileDefault',
    };

void main() {
  test('sums ticks, pauses, blocks and contrast for one child and day',
      () async {
    final db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    final clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 1000);
    final ledger =
        Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
    await ledger.open();

    // Session 1: 10 ticks, 2 of them inattentive, one pause of 3 s, contrast 20 then 25.
    ledger.append(EventType.sessionStarted, started(child), sessionId: s1);
    for (var i = 0; i < 10; i++) {
      clock.advance(const Duration(seconds: 1));
      ledger.append(
          EventType.sessionTick,
          {
            'seq': i,
            'playbackPositionMs': 1000 * i,
            'contrastPercent': i < 5 ? 20 : 25,
            'maskSeed': 1,
            'attentive': i == 2 || i == 3 ? false : null,
            'distanceInRange': i % 2 == 0,
          },
          sessionId: s1);
    }
    ledger.append(EventType.sessionPaused, {'cause': 'child'}, sessionId: s1);
    ledger.append(EventType.sessionResumed, {'pausedForMs': 3200},
        sessionId: s1);
    ledger.append(
        EventType.adverseEventReported,
        {
          'reportId': '7a2d1d3e-0000-4000-8000-00000000eeee',
          'kind': 'headache',
          'severity': 'mild',
          'reportedBy': 'parent'
        },
        sessionId: s1);
    ledger.append(
        EventType.sessionEnded,
        {
          'endReason': 'completed',
          'elapsedSeconds': 10,
          'attentiveSeconds': 8,
          'pausedSeconds': 3,
          'pauseCount': 1
        },
        sessionId: s1);
    // Session 2: another child, same day; must not count.
    ledger.append(EventType.sessionStarted, started(otherChild), sessionId: s2);
    ledger.append(
        EventType.sessionTick,
        {
          'seq': 0,
          'playbackPositionMs': 0,
          'contrastPercent': 50,
          'maskSeed': 1
        },
        sessionId: s2);
    // Session 3: same child, next day; must not count.
    clock.advance(const Duration(days: 1));
    ledger.append(EventType.sessionStarted, started(child), sessionId: s3);
    ledger.append(
        EventType.sessionTick,
        {
          'seq': 0,
          'playbackPositionMs': 0,
          'contrastPercent': 90,
          'maskSeed': 1
        },
        sessionId: s3);
    await ledger.flush();

    final summary = computeDailySummary(
      events: ledger.allEvents(),
      childId: child,
      date: '2027-01-12',
      prescribedSeconds: 3600,
      computedAt: formatTimestamp(clock.now()),
    );
    expect(summary.elapsedSeconds, 10);
    expect(summary.attentiveSeconds, 8);
    expect(summary.pausedSeconds, 3);
    expect(summary.blocks, 1);
    expect(summary.pauseCount, 1);
    expect(summary.contrastMinPercent, 20);
    expect(summary.contrastMaxPercent, 25);
    expect(summary.distanceInRangeFraction, 0.5);
    expect(summary.adverseEvents, 1);
    expect(summary.lastLedgerSeq, ledger.head.seq);
    expect(
        SpecSchemas.instance
            .validate('daily_summary.schema.json', summary.toJson()),
        isEmpty);

    final empty = computeDailySummary(
        events: ledger.allEvents(),
        childId: child,
        date: '2027-01-11',
        prescribedSeconds: 3600,
        computedAt: formatTimestamp(clock.now()));
    expect(empty.elapsedSeconds, 0);
    expect(empty.contrastMinPercent, isNull);
    expect(empty.distanceInRangeFraction, isNull);
    expect(
        SpecSchemas.instance
            .validate('daily_summary.schema.json', empty.toJson()),
        isEmpty);
    db.close();
  });
}
