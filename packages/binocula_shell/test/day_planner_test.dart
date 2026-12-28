/// Planning a day: the gate, the block length and the once-a-day contrast
/// decision drawn from the ledger.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late FakeClock clock;
  late AppRuntime rt;
  late DayPlanner planner;
  late String Function() newId;

  setUp(() async {
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 1000);
    rt = await Bootstrap.start(testConfig(clock: clock));
    rt.bindChild(exampleChild());
    planner = DayPlanner(rt);
    newId = idSource();
  });
  tearDown(() => rt.shutdown());

  /// Ledgers a finished session of [attentiveSeconds] at [at] (UTC), the
  /// way the Core writes one.
  void session(DateTime at, int attentiveSeconds) {
    final id = newId();
    clock.setWall(at);
    rt.kernel.record(
        EventType.sessionStarted,
        <String, Object?>{
          'childId': rt.child!.id,
          'prescriptionId': exampleRamp().id,
          'plannedMinutes': 20,
          'fellowContrastPercent': 20,
          'displayMode': 'anaglyph',
          'deviceId': 'iphone_12',
          'pxPerDeg': 110.0,
          'distanceCm': 35.0,
          'distanceSource': 'profileDefault',
        },
        sessionId: id);
    for (var i = 0; i < attentiveSeconds; i++) {
      rt.kernel.record(
          EventType.sessionTick,
          <String, Object?>{
            'seq': i,
            'playbackPositionMs': i * 1000,
            'contrastPercent': 20,
            'maskSeed': 1,
            'attentive': true,
          },
          sessionId: id);
    }
    rt.kernel.record(
        EventType.sessionEnded,
        <String, Object?>{
          'endReason': 'completed',
          'elapsedSeconds': attentiveSeconds,
          'attentiveSeconds': attentiveSeconds,
          'pausedSeconds': 0,
          'pauseCount': 0,
        },
        sessionId: id);
  }

  test('without a prescription nothing can start', () async {
    final p = await planner.plan();
    expect(p.gate.blocks, [TherapyBlock.noPrescription]);
    expect(p.canStart, isFalse);
    expect(p.contrast, isNull);
  });

  test('first day: initial contrast decided once and stored; a full block',
      () async {
    rt.prescriptions.save(exampleRamp());
    final p = await planner.plan();
    expect(p.gate.allowed, isTrue);
    expect(p.nextBlockMinutes, 30, reason: 'remaining 60 capped at maxBlock');
    expect(p.contrast!.fellowContrastPercent, 20);
    expect(p.contrast!.reason, ContrastReason.initial);
    expect(rt.contrastStates.forDate(rt.child!.id, '2027-01-12'), isNotNull);
    final again = await planner.plan();
    expect(again.contrast!.reason, ContrastReason.initial,
        reason: 'same decision all day');
    expect(
        rt.ledger.allEvents().where((e) => e.type == EventType.contrastChanged),
        isEmpty);
    expect(p.canStart, isTrue);
  });

  test(
      'a qualifying yesterday steps up once and ledgers the change; dose today shortens the block',
      () async {
    rt.prescriptions.save(exampleRamp());
    clock.setWall(DateTime.utc(2027, 1, 11, 9));
    await planner.plan(); // yesterday's decision: initial 20
    session(DateTime.utc(2027, 1, 11, 10), 20 * 60);
    session(DateTime.utc(2027, 1, 12, 9), 40 * 60);
    final p = await planner.plan();
    expect(p.contrast!.fellowContrastPercent, 25);
    expect(p.contrast!.reason, ContrastReason.stepUpQualified);
    expect(p.summary!.attentiveSeconds, 40 * 60);
    expect(p.nextBlockMinutes, 20, reason: '60 minus 40 done');
    await rt.ledger.flush();
    final changed = rt.ledger
        .allEvents()
        .where((e) => e.type == EventType.contrastChanged)
        .single;
    expect(changed.payload,
        {'fromPercent': 20, 'toPercent': 25, 'reason': 'stepUpQualified'});
    for (final e in rt.ledger.allEvents()) {
      expect(rt.specValidator.validateEvent(e.type, e.payload), isEmpty);
    }
  });

  test('a symptom reported since the last decision steps down', () async {
    rt.prescriptions.save(exampleRamp());
    clock.setWall(DateTime.utc(2027, 1, 11, 9));
    await planner.plan();
    session(DateTime.utc(2027, 1, 11, 10), 20 * 60);
    clock.setWall(DateTime.utc(2027, 1, 11, 18));
    rt.kernel.record(EventType.adverseEventReported, <String, Object?>{
      'reportId': newId(),
      'kind': 'eyeStrain',
      'severity': 'mild',
      'reportedBy': 'parent',
    });
    clock.setWall(DateTime.utc(2027, 1, 12, 9));
    final p = await planner.plan();
    expect(p.contrast!.fellowContrastPercent, 15);
    expect(p.contrast!.reason, ContrastReason.stepDownDifficulty);
  });

  test('a changed policy holds the level for the day', () async {
    rt.prescriptions.save(exampleRamp());
    clock.setWall(DateTime.utc(2027, 1, 11, 9));
    await planner.plan();
    session(DateTime.utc(2027, 1, 11, 10), 20 * 60);
    final rx = exampleRamp();
    rt.prescriptions.save(Prescription.fromJson({
      ...rx.toJson(),
      'id': newId(),
      'validFrom': '2027-01-12',
      'contrastPolicy': <String, Object?>{
        ...(rx.toJson()['contrastPolicy']! as Map).cast<String, Object?>(),
        'stepUpPercent': 10,
      },
    }));
    clock.setWall(DateTime.utc(2027, 1, 12, 9));
    final p = await planner.plan();
    expect(p.contrast!.reason, ContrastReason.policyChanged);
    expect(p.contrast!.fellowContrastPercent, 20);
  });

  test('an open safety pause and a day already done both stop a start',
      () async {
    rt.prescriptions.save(exampleRamp());
    session(DateTime.utc(2027, 1, 12, 10), 60 * 60);
    final done = await planner.plan();
    expect(done.gate.allowed, isTrue);
    expect(done.nextBlockMinutes, isNull);
    expect(done.canStart, isFalse);
    rt.kernel.record(EventType.safetyPauseRaised, <String, Object?>{
      'pauseId': newId(),
      'raisedBy': 'parent',
      'reason': 'doubleVision',
    });
    final paused = await planner.plan();
    expect(paused.gate.blocks, [TherapyBlock.safetyPauseOpen]);
    expect(paused.canStart, isFalse);
  });
}
