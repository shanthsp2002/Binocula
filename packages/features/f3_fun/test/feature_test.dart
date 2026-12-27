/// The feature through the Kit interfaces with test doubles: a session's
/// events become cues and a sticker; the prescription cap; the showed-up
/// rule; experiment arms; ticks of another session are ignored.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f3_fun/f3_fun.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const String child = 'c0ffee00-0000-4000-8000-000000000001';

void main() {
  late MemoryStore store;
  late FakeRegistry registry;
  late FakeContext context;
  late F3FunFeature f3;
  late List<CompanionCue> cues;
  late List<StickerGrant> grants;
  var seq = 0;
  var reduce = false;

  Map<String, Object?> started(String sessionId, {int planned = 20}) => {
        'childId': child,
        'prescriptionId': '7a2d1d3e-0000-4000-8000-00000000aaaa',
        'deviceId': 'dev_1',
        'displayMode': 'anaglyph',
        'plannedMinutes': planned,
        'fellowContrastPercent': 20.0,
        'pxPerDeg': 40.0,
        'distanceCm': 35.0,
        'distanceSource': 'assumed',
      };

  /// Plays a whole session: start, [seconds] ticks one second apart from
  /// [at], then the end.
  Future<void> play(String sessionId, DateTime at,
      {int planned = 20,
      int seconds = 1200,
      int inattentive = 0,
      String endReason = 'completed'}) async {
    registry.deliver(Delivered(
        EventType.sessionStarted, started(sessionId, planned: planned),
        seq: ++seq, tsWall: at.toIso8601String(), sessionId: sessionId));
    var wall = at;
    for (var i = 0; i < seconds; i++) {
      wall = wall.add(const Duration(seconds: 1));
      registry.deliver(Delivered(
          EventType.sessionTick,
          {
            'seq': i,
            'playbackPositionMs': i * 1000,
            'contrastPercent': 20.0,
            'maskSeed': 1,
            'attentive': i < inattentive ? false : null
          },
          seq: ++seq,
          tsWall: wall.toIso8601String(),
          sessionId: sessionId));
    }
    registry.deliver(Delivered(
        EventType.sessionEnded,
        {
          'endReason': endReason,
          'elapsedSeconds': seconds,
          'attentiveSeconds': seconds - inattentive,
          'pausedSeconds': 0,
          'pauseCount': 0
        },
        seq: ++seq,
        tsWall: wall.toIso8601String(),
        sessionId: sessionId));
    await f3.settle();
  }

  setUp(() async {
    store = MemoryStore();
    registry = FakeRegistry();
    context = FakeContext(store, FixedClock(DateTime.utc(2027, 1, 20, 17)));
    context.prescriptions.summary = localRx(dailyMinutes: 40);
    reduce = false;
    f3 = F3FunFeature(reducedMotion: () => reduce);
    await f3.migrate(null, store);
    f3.register(registry, context);
    cues = <CompanionCue>[];
    grants = <StickerGrant>[];
    f3.cues.listen(cues.add);
    f3.grants.listen(grants.add);
    seq = 0;
  });

  test('a completed block gives greet, milestones, finished and one sticker',
      () async {
    reduce = true;
    await play('s1', DateTime.utc(2027, 1, 20, 17));
    await Future<void>.delayed(Duration.zero);
    expect(cues.map((c) => c.kind), [
      CueKind.greet,
      CueKind.quarter,
      CueKind.half,
      CueKind.threeQuarters,
      CueKind.nearlyDone,
      CueKind.finished
    ]);
    expect(cues.every((c) => c.reducedMotion), isTrue);
    expect(grants.length, 1);
    expect(grants.single.reason, GrantReason.finished);
    expect(grants.single.date, '2027-01-20');
    expect(
        (await f3.grantFor(child, 's1'))!.stickerId, grants.single.stickerId);
    expect(f3.lastRefusal, isNull);
    expect(context.logger.lines, contains('info sticker granted'));
    expect((await f3.book.summary(child, '2027-01-20')).total, 1);
  });

  test(
      'the second block crosses the 40-minute target and earns; the third does not',
      () async {
    await play('s1', DateTime.utc(2027, 1, 20, 17));
    await play('s2', DateTime.utc(2027, 1, 20, 18));
    await play('s3', DateTime.utc(2027, 1, 20, 19));
    await Future<void>.delayed(Duration.zero);
    expect(grants.map((g) => g.sessionId), ['s1', 's2']);
    expect(f3.lastRefusal, NoGrantReason.prescriptionMet);
    // Different stickers while uncollected ones remain.
    expect(grants[0].stickerId, isNot(grants[1].stickerId));
    // Next day the cap resets.
    await play('s4', DateTime.utc(2027, 1, 21, 17));
    await Future<void>.delayed(Duration.zero);
    expect(grants.length, 3);
  });

  test(
      'showing up earns once a day; too short earns nothing; the companion says goodbye kindly',
      () async {
    await play('s1', DateTime.utc(2027, 1, 20, 17),
        seconds: 420, endReason: 'childStopped');
    await play('s2', DateTime.utc(2027, 1, 20, 18),
        seconds: 420, endReason: 'parentStopped');
    await play('s3', DateTime.utc(2027, 1, 20, 19),
        seconds: 120, endReason: 'childStopped');
    await Future<void>.delayed(Duration.zero);
    expect(grants.map((g) => g.reason), [GrantReason.showedUp]);
    expect(f3.lastRefusal, NoGrantReason.tooShort);
    expect(cues.where((c) => c.kind == CueKind.goodbye).length, 3);
    expect(cues.where((c) => c.kind == CueKind.finished), isEmpty);
  });

  test('inattentive seconds do not count toward milestones or the cap',
      () async {
    await play('s1', DateTime.utc(2027, 1, 20, 17),
        seconds: 1200, inattentive: 600);
    await Future<void>.delayed(Duration.zero);
    // 600 attentive of a 1200-second block: quarter and half only.
    expect(cues.map((c) => c.kind),
        [CueKind.greet, CueKind.quarter, CueKind.half, CueKind.finished]);
    expect(grants.length, 1);
  });

  test(
      'experiment arms: stickersOnly silences the companion, off grants nothing',
      () async {
    await f3.experiment.save(const FunSettings(
        arm: FunArm.stickersOnly, assignedAt: '2027-01-01T00:00:00.000Z'));
    await play('s1', DateTime.utc(2027, 1, 20, 17));
    await Future<void>.delayed(Duration.zero);
    expect(cues, isEmpty);
    expect(grants.length, 1);
    await f3.experiment.save(const FunSettings(
        arm: FunArm.off, assignedAt: '2027-01-02T00:00:00.000Z'));
    await play('s2', DateTime.utc(2027, 1, 21, 17));
    await Future<void>.delayed(Duration.zero);
    expect(grants.length, 1);
    expect(f3.lastRefusal, NoGrantReason.stickersOff);
    final loaded = await f3.experiment.load('x');
    expect(loaded.arm, FunArm.off);
    expect(FunSettings.fromJson(loaded.toJson()).assignedAt,
        '2027-01-02T00:00:00.000Z');
    expect(
        (await Experiment(MemoryStore()).load('2027-01-20T17:00:00.000Z')).arm,
        FunArm.full,
        reason: 'default arm');
  });

  test('ticks and ends of another session are ignored', () async {
    registry.deliver(Delivered(EventType.sessionStarted, started('s1'),
        seq: 1, tsWall: '2027-01-20T17:00:00.000Z', sessionId: 's1'));
    registry.deliver(Delivered(
        EventType.sessionEnded,
        {
          'endReason': 'completed',
          'elapsedSeconds': 1200,
          'attentiveSeconds': 1200,
          'pausedSeconds': 0,
          'pauseCount': 0
        },
        seq: 2,
        tsWall: '2027-01-20T17:20:00.000Z',
        sessionId: 'other'));
    await f3.settle();
    expect(grants, isEmpty);
    await f3.dispose();
  });
}
