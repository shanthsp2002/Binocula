/// A block from start to end through the real Core session engine and the
/// fake engine port: dose ticked by the engine's statistics, stages through
/// the Core controller, interruptions, failures, content ending, and a
/// ledger that verifies.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late FakeClock clock;
  late AppRuntime rt;
  late FakeEngine engine;
  late SessionCoordinator coordinator;
  late FeatureSet features;
  late List<BlockPhase> phases;

  setUp(() async {
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 1000);
    rt = await Bootstrap.start(testConfig(clock: clock));
    rt.bindChild(exampleChild());
    rt.prescriptions.save(exampleRamp());
    final ids = idSource();
    features = FeatureSet.build(rt, nullPorts(ids));
    await features.loadInto(rt);
    engine = FakeEngine();
    coordinator = SessionCoordinator(rt,
        engineFactory: (
                {required viewportWidthPx, required viewportHeightPx}) async =>
            engine,
        newId: ids,
        resumeWindow: const Duration(minutes: 10));
    phases = <BlockPhase>[];
  });
  tearDown(() => rt.shutdown());

  Future<BlockHandle> start({int? minutes}) async {
    final plan = await DayPlanner(rt).plan();
    final h = await coordinator.start(BlockRequest(
      plan: plan,
      content: const FileContentRef('/videos/a.mp4'),
      viewportWidthPx: 64,
      viewportHeightPx: 36,
      contentId: 'local_a',
      plannedMinutes: minutes,
    ));
    h.phases.listen(phases.add);
    return h;
  }

  /// [n] seconds of playback.
  Future<void> play(FakeEngine e, int n, {int from = 0}) async {
    for (var i = 0; i < n; i++) {
      clock.advance(const Duration(seconds: 1));
      await e.second((from + i + 1) * 1000);
    }
  }

  test(
      'a block: content loaded, mask uploaded, stages via the Core, dose ticked, completed',
      () async {
    final h = await start(minutes: 1);
    expect(h.phase, BlockPhase.playing);
    expect(engine.loaded, const FileContentRef('/videos/a.mp4'));
    expect(engine.calls, containsAllInOrder(['load', 'mask', 'play']));
    expect(engine.params.last['fellowContrast'], 0.2);
    expect(rt.kernel.sensors.pxPerDeg, isNotNull, reason: 'sensors attached');
    expect(coordinator.current, same(h));
    await expectLater(
        coordinator.start(BlockRequest(
            plan: await DayPlanner(rt).plan(),
            content: const FileContentRef('x'),
            viewportWidthPx: 1,
            viewportHeightPx: 1)),
        throwsStateError,
        reason: 'one block at a time');

    // F9 enables the vignette through its Kit handle; the engine sees it.
    rt.kernel.stageController.enable(StageId.vignette, {'strength': 0.3});
    expect(
        ((engine.params.last['stages']! as Map)['vignette'] as Map)['enabled'],
        isTrue);
    expect(rt.kernel.stageController.isActive(StageId.vignette), isTrue);
    engine.report(const EngineStageDroppedReport(
        stageId: 'vignette', measuredMs: 0.9, budgetMs: 0.5));
    expect(rt.kernel.stageController.isActive(StageId.vignette), isFalse);

    await play(engine, 30);
    expect(h.elapsedSeconds, 30);
    expect(h.progress, closeTo(0.5, 1e-9));
    await play(engine, 30, from: 30);
    expect(h.phase, BlockPhase.ended);
    expect(h.endReason, EndReason.completed);
    expect(coordinator.current, isNull);
    expect(engine.disposed, isTrue);
    expect(rt.kernel.sensors.pxPerDeg, isNull, reason: 'sensors detached');
    expect(rt.kernel.stageController.isActive(StageId.vignette), isTrue,
        reason: 'still requested for the next block, no longer dropped');
    expect(phases, [BlockPhase.ended],
        reason: 'the handle is returned already playing; later changes stream');

    await rt.ledger.flush();
    final events = rt.ledger.allEvents();
    final started =
        events.singleWhere((e) => e.type == EventType.sessionStarted);
    expect(started.payload['contentId'], 'local_a');
    expect(started.payload['fellowContrastPercent'], 20);
    expect(events.where((e) => e.type == EventType.sessionTick), hasLength(60));
    final dropped = events.singleWhere((e) => e.type == EventType.stageDropped);
    expect(dropped.payload, {
      'stageId': 'vignette',
      'reason': 'overBudget',
      'measuredMs': 0.9,
      'budgetMs': 0.5
    });
    expect(dropped.sessionId, h.sessionId);
    final ended = events.singleWhere((e) => e.type == EventType.sessionEnded);
    expect(ended.payload['attentiveSeconds'], 60);
    for (final e in events) {
      expect(rt.specValidator.validateEvent(e.type, e.payload), isEmpty,
          reason: e.type.name);
    }
    expect(rt.ledger.verify().integrity, LedgerIntegrity.ok);
    final plan = await DayPlanner(rt).plan();
    expect(plan.summary!.attentiveSeconds, 60);
    expect(plan.nextBlockMinutes, 30, reason: '59 minutes left, capped');
  });

  test('background within the window resumes; beyond it closes the block',
      () async {
    final h = await start(minutes: 5);
    await play(engine, 10);
    await h.lifecycle(LifecycleEvent.background);
    expect(h.phase, BlockPhase.paused);
    expect(h.pauseCause, PauseCause.background);
    expect(engine.calls.last, 'pause');
    clock.advance(const Duration(minutes: 3));
    await engine.second(11000);
    expect(h.elapsedSeconds, 10, reason: 'no dose while paused');
    await h.lifecycle(LifecycleEvent.foreground);
    expect(h.phase, BlockPhase.playing);
    expect(engine.calls.last, 'play');
    await play(engine, 5, from: 10);
    expect(h.elapsedSeconds, 15);

    await h.lifecycle(LifecycleEvent.background);
    clock.advance(const Duration(minutes: 11));
    await h.lifecycle(LifecycleEvent.foreground);
    expect(h.phase, BlockPhase.ended);
    expect(h.endReason, EndReason.interruptedTimeout);
    await rt.ledger.flush();
    final types = rt.ledger.allEvents().map((e) => e.type).toList();
    expect(types.where((t) => t == EventType.appBackgrounded), hasLength(2));
    expect(types.where((t) => t == EventType.appForegrounded), hasLength(2));
    expect(types.where((t) => t == EventType.sessionPaused), hasLength(2));
    expect(types.where((t) => t == EventType.sessionResumed), hasLength(1));
  });

  test('a call holds the block until it ends; child pause and stop', () async {
    final h = await start(minutes: 5);
    await play(engine, 5);
    await h.lifecycle(LifecycleEvent.callStarted);
    expect(h.pauseCause, PauseCause.call);
    await h.lifecycle(LifecycleEvent.foreground);
    expect(h.phase, BlockPhase.paused, reason: 'still in the call');
    await h.resume();
    expect(h.phase, BlockPhase.paused, reason: 'resume refused during a call');
    clock.advance(const Duration(minutes: 2));
    await h.lifecycle(LifecycleEvent.callEnded);
    expect(h.phase, BlockPhase.playing);

    await h.pauseByChild();
    expect(h.pauseCause, PauseCause.child);
    await h.resume();
    expect(h.phase, BlockPhase.playing);
    await h.stop();
    expect(h.endReason, EndReason.childStopped);
    expect(coordinator.current, isNull);
    // A new block can follow.
    engine = FakeEngine();
    final next = await start(minutes: 2);
    expect(next.phase, BlockPhase.playing);
    await next.stop(byParent: true);
    expect(next.endReason, EndReason.parentStopped);
  });

  test(
      'content ending asks for more; a fatal engine failure ends with engineError',
      () async {
    final h = await start(minutes: 5);
    await play(engine, 3);
    engine.report(const EngineEndedReport());
    await settle();
    expect(h.phase, BlockPhase.needsContent);
    expect(h.pauseCause, PauseCause.engine);
    await h.continueWith(const FileContentRef('/videos/b.mp4'));
    expect(engine.loaded, const FileContentRef('/videos/b.mp4'));
    expect(h.phase, BlockPhase.playing);
    await play(engine, 2, from: 3);
    expect(h.elapsedSeconds, 5);

    engine.report(const EngineFailureReport(
        code: 'gpu_lost', message: 'context lost', fatal: false));
    await settle();
    expect(h.phase, BlockPhase.playing, reason: 'non-fatal is logged only');
    engine.report(const EngineFailureReport(
        code: 'decoder', message: 'dead', fatal: true));
    await settle();
    expect(h.phase, BlockPhase.ended);
    expect(h.endReason, EndReason.engineError);
    await rt.ledger.flush();
    final errors = rt.ledger
        .allEvents()
        .where((e) => e.type == EventType.engineError)
        .toList();
    expect(errors.map((e) => e.payload['code']), ['gpu_lost', 'decoder']);
    expect(rt.ledger.verify().integrity, LedgerIntegrity.ok);
  });

  test('a plan that forbids a start is refused before any engine is made',
      () async {
    rt.kernel.record(EventType.safetyPauseRaised, <String, Object?>{
      'pauseId': idSource()(),
      'raisedBy': 'parent',
      'reason': 'doubleVision',
    });
    final plan = await DayPlanner(rt).plan();
    expect(plan.canStart, isFalse);
    await expectLater(
        coordinator.start(BlockRequest(
            plan: plan,
            content: const FileContentRef('/videos/a.mp4'),
            viewportWidthPx: 64,
            viewportHeightPx: 36)),
        throwsStateError);
    expect(engine.calls, isEmpty);
  });
}
