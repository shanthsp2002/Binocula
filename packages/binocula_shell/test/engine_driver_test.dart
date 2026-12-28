/// The engine adapter: stages folded into parameters, drops honoured,
/// reports mapped, and the app-wide controller's replay.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:json_schema/json_schema.dart';
import 'package:test/test.dart';

import 'helpers.dart';

Map<String, Object?> baseParams() => const EngineParams(
      amblyopicEye: 'left',
      fellowContrastPercent: 25,
      meanLuminanceWindowFrames: 30,
      maskTextureId: 1,
      previousMaskTextureId: null,
      maskWidthPx: 64,
      maskHeightPx: 36,
      crossFade: 1.0,
      encoder: AnaglyphParams(
          amblyopicChannel: 'red',
          calibrationMatrix: AnaglyphParams.identityMatrix),
      targetFps: 60,
      blur: BlurStageParams(
          enabled: false,
          centerX: 0.5,
          centerY: 0.5,
          radiusPx: 80,
          sigmaPx: 40,
          featherPx: 20),
    ).toJson();

void main() {
  late FakeEngine engine;
  late JsonSchema schema;

  setUpAll(() {
    final specs = loadSpecs();
    schema = JsonSchema.create(specs.schemas['engine_params.schema.json']!,
        refProvider: RefProvider.sync(
            (ref) => specs.schemas[Uri.parse(ref).pathSegments.last]));
  });

  setUp(() => engine = FakeEngine());

  void valid(Map<String, Object?> p) =>
      expect(schema.validate(p).errors, isEmpty, reason: '$p');

  test('folds enabled stages into every parameter set and re-pushes', () {
    final d = EngineRenderDriver(engine);
    d.enable(StageId.vignette, {'strength': 0.3});
    expect(engine.params, isEmpty,
        reason: 'nothing to push before the Core sets params');
    d.setParams(baseParams());
    final stages = engine.params.single['stages']! as Map<String, Object?>;
    expect(stages['vignette'],
        {'budgetMs': 0.5, 'strength': 0.3, 'enabled': true});
    expect((stages['fixationBlur']! as Map)['enabled'], isFalse);
    valid(engine.params.last);
    d.enable(StageId.fixationBlur, {
      'enabled': true,
      'center': {'x': 0.2, 'y': 0.7},
      'radiusPx': 90.0,
      'sigmaPx': 45.0,
      'featherPx': 20.0,
      'budgetMs': 2.0,
    });
    final blur = (engine.params.last['stages']! as Map)['fixationBlur'] as Map;
    expect(blur['enabled'], isTrue);
    expect((blur['center'] as Map)['x'], 0.2);
    expect(blur['radiusPx'], 90.0);
    valid(engine.params.last);
    d.update(StageId.fixationBlur, {
      'center': {'x': 0.4, 'y': 0.4}
    });
    expect(
        ((engine.params.last['stages']! as Map)['fixationBlur']
            as Map)['center'],
        {'x': 0.4, 'y': 0.4});
    expect(d.isActive(StageId.fixationBlur), isTrue);
    d.disable(StageId.fixationBlur);
    expect(
        ((engine.params.last['stages']! as Map)['fixationBlur']
            as Map)['enabled'],
        isFalse,
        reason: 'back to the Core\'s disabled blur');
    expect(d.isActive(StageId.fixationBlur), isFalse);
    d.update(StageId.colorMatrix, {
      'matrix': <double>[1, 0, 0, 0, 1, 0, 0, 0, 1]
    });
    expect((engine.params.last['stages']! as Map).containsKey('colorMatrix'),
        isFalse,
        reason: 'update of a stage never enabled is ignored');
    valid(engine.params.last);
  });

  test('a dropped stage is disabled in the engine, inactive, and reported once',
      () {
    StageId? dropped;
    final d =
        EngineRenderDriver(engine, onStageDropped: (id, m, b) => dropped = id)
          ..setParams(baseParams())
          ..enable(StageId.vignette, {'strength': 0.3});
    expect(d.isActive(StageId.vignette), isTrue);
    engine.report(const EngineStageDroppedReport(
        stageId: 'vignette', measuredMs: 0.9, budgetMs: 0.5));
    expect(dropped, StageId.vignette);
    expect(d.isActive(StageId.vignette), isFalse);
    expect(
        ((engine.params.last['stages']! as Map)['vignette'] as Map)['enabled'],
        isFalse);
    expect(d.dropped, {StageId.vignette});
    final n = engine.params.length;
    engine.report(const EngineStageDroppedReport(
        stageId: 'vignette', measuredMs: 0.9, budgetMs: 0.5));
    expect(engine.params.length, n, reason: 'second report changes nothing');
    engine.report(const EngineStageDroppedReport(
        stageId: 'nonsense', measuredMs: 1, budgetMs: 1));
    expect(d.dropped, {StageId.vignette});
    valid(engine.params.last);
  });

  test('maps stats, failures and the end of content', () async {
    EngineStatsSample? stats;
    EngineFailureReport? failure;
    var ended = 0;
    EngineRenderDriver(engine,
        onStats: (s) => stats = s,
        onFailure: (f) => failure = f,
        onEnded: () => ended++);
    engine.report(const EngineStatsReport(
        positionMs: 5000, frameTimeP95Ms: 14.2, droppedFrames: 1));
    expect(stats!.playbackPositionMs, 5000);
    expect(stats!.frameTimeP95Ms, 14.2);
    expect(stats!.droppedFrames, 1);
    engine.report(const EngineFailureReport(
        code: 'decoder', message: 'boom', fatal: true));
    expect(failure!.fatal, isTrue);
    engine.report(const EngineEndedReport());
    expect(ended, 1);
  });

  test('the app-wide controller records between sessions and replays', () {
    final c = ShellStageController();
    c.enable(StageId.vignette, {'strength': 0.2});
    expect(c.isActive(StageId.vignette), isTrue,
        reason: 'recorded as requested while no engine runs');
    final d = EngineRenderDriver(engine)..setParams(baseParams());
    c.attach(d);
    expect(
        ((engine.params.last['stages']! as Map)['vignette'] as Map)['strength'],
        0.2,
        reason: 'replayed into the session driver');
    c.update(StageId.vignette, {'strength': 0.4});
    expect(
        ((engine.params.last['stages']! as Map)['vignette'] as Map)['strength'],
        0.4);
    engine.report(const EngineStageDroppedReport(
        stageId: 'vignette', measuredMs: 1, budgetMs: 0.5));
    expect(c.isActive(StageId.vignette), isFalse,
        reason: 'the driver knows it was dropped');
    c.detach();
    expect(c.isActive(StageId.vignette), isTrue,
        reason: 'still requested for the next session');
    c.disable(StageId.vignette);
    expect(c.isActive(StageId.vignette), isFalse);
    final second = FakeEngine();
    c.attach(EngineRenderDriver(second)..setParams(baseParams()));
    expect((second.params.last['stages']! as Map).containsKey('vignette'),
        isFalse);
  });
}
