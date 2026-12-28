/// A game in play: placements, contrast, the vignette and determinism.
library;

import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f9_games/f9_games.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late FakeGeometry geometry;
  late FakeStageHandle vignette;

  setUp(() {
    geometry = FakeGeometry();
    vignette = FakeStageHandle(StageId.vignette);
  });

  GamePlay play({double contrast = 0.2, int seed = 1, int level = 1}) =>
      GamePlay(
        gameById('balloon_pop')!,
        fellowContrast: contrast,
        geometry: geometry,
        vignette: vignette,
        difficulty: DifficultyTracker(level: level),
        random: Random(seed),
      );

  test('a round places each eye\'s elements at the right contrast and size',
      () {
    final p = play();
    final r = p.startRound();
    expect(r.index, 0);
    expect(r.durationMs, 45000);
    final targets = r.elements.where((e) => e.role == 'target').toList();
    expect(targets, hasLength(6));
    for (final t in targets) {
      expect(t.eye, ElementEye.amblyopic);
      expect(t.contrast, 1.0);
      expect(t.sizeDeg, 3.0);
      expect(t.sizePx, 120.0);
      expect(t.x, inInclusiveRange(0.1, 0.9));
      expect(t.y, inInclusiveRange(0.1, 0.9));
    }
    final cursor = r.elements.singleWhere((e) => e.role == 'cursor');
    expect(cursor.eye, ElementEye.fellow);
    expect(cursor.contrast, 0.2, reason: "the Core's fellow contrast");
    expect(r.elements.where((e) => e.role == 'hazard'), hasLength(1));
    final bg = r.elements.singleWhere((e) => e.role == 'background');
    expect(bg.contrast, 1.0);
    expect((bg.x, bg.y), (0.5, 0.5));
    expect(r.forEye(ElementEye.fellow), hasLength(2));
    expect(vignette.calls, ['enable']);
    expect(vignette.last, {'strength': roundVignetteStrength});
    expect(() => p.startRound(), throwsStateError);
    expect(
        p.endRound(const RoundResult(
            hits: 6, misses: 0, hazardsHit: 0, durationMs: 45000)),
        2);
    expect(vignette.calls.last, 'disable');
    expect(
        () => p.endRound(const RoundResult(
            hits: 0, misses: 0, hazardsHit: 0, durationMs: 1)),
        throwsStateError);
    final next = p.startRound();
    expect(next.params.level, 2);
    expect(next.elements.where((e) => e.role == 'target').first.sizeDeg,
        lessThan(3.0));
    expect(p.summary.rounds, 1);
    expect(p.summary.hits, 6);
    expect(
        p.summary.toJson(), GameSummary.fromJson(p.summary.toJson()).toJson());
  });

  test(
      'a dropped vignette is re-enabled, never updated; no geometry gives null sizes',
      () {
    final p = play();
    p.startRound();
    p.endRound(
        const RoundResult(hits: 3, misses: 3, hazardsHit: 0, durationMs: 1));
    vignette.active = true; // the engine kept it on
    p.startRound();
    expect(vignette.calls.last, 'update');
    p.endRound(
        const RoundResult(hits: 3, misses: 3, hazardsHit: 0, durationMs: 1));
    vignette.drop();
    p.startRound();
    expect(vignette.calls.last, 'enable', reason: 'dropped: enable again');
    geometry.ppd = null;
    p.endRound(
        const RoundResult(hits: 3, misses: 3, hazardsHit: 0, durationMs: 1));
    expect(p.startRound().elements.first.sizePx, isNull);
  });

  test('deterministic for a seed; a broken spec is refused', () {
    final a =
        play(seed: 7).startRound().elements.map((e) => e.toJson()).toList();
    final b =
        play(seed: 7).startRound().elements.map((e) => e.toJson()).toList();
    expect(a, b);
    expect(
        () => GamePlay(
              const GameSpec(
                  id: 'x',
                  name: 'x',
                  minAgeYears: 7,
                  roundSeconds: 1,
                  elements: [
                    GameElement(
                        role: 'target', eye: ElementEye.both, essential: true),
                  ]),
              fellowContrast: 0.2,
              geometry: geometry,
            ),
        throwsArgumentError);
  });
}
