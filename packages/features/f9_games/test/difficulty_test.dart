/// Performance-aware difficulty.
library;

import 'package:f9_games/f9_games.dart';
import 'package:test/test.dart';

RoundResult round(int hits, int misses, {int hazards = 0}) => RoundResult(
    hits: hits, misses: misses, hazardsHit: hazards, durationMs: 45000);

void main() {
  test('levels scale size down and speed and counts up', () {
    final l1 = paramsFor(1);
    final l10 = paramsFor(10);
    expect(l1.sizeScale, 1.0);
    expect(l10.sizeScale, closeTo(0.55, 1e-9));
    expect(l1.speedDegPerSecond, 2.0);
    expect(l10.speedDegPerSecond, 11.0);
    expect(l1.targetsPerRound, 6);
    expect(l10.targetsPerRound, 12);
    expect(l1.hazardsPerRound, 1);
    expect(l10.hazardsPerRound, 5);
    expect(paramsFor(0).level, 1);
    expect(paramsFor(99).level, 10);
    expect(paramsFor(5).toJson()['level'], 5);
  });

  test('success rate counts hazards against hits', () {
    expect(round(8, 2).successRate, 0.8);
    expect(round(8, 2, hazards: 3).successRate, 0.5);
    expect(round(1, 9, hazards: 5).successRate, 0.0);
    expect(round(0, 0).successRate, 0.0);
    expect(round(5, 5).toJson()['hits'], 5);
  });

  test('a staircase: up at 80 percent, down under 50, and a struggle flag', () {
    final d = DifficultyTracker();
    expect(d.record(round(9, 1)), 2);
    expect(d.record(round(10, 0)), 3);
    expect(d.record(round(6, 4)), 3, reason: 'between the bands: hold');
    expect(d.record(round(3, 7)), 2);
    expect(d.record(round(2, 8)), 1);
    expect(d.suggestDifficultyReport, isFalse);
    d.record(round(2, 8));
    d.record(round(2, 8));
    expect(d.suggestDifficultyReport, isFalse, reason: 'two rounds');
    d.record(round(2, 8));
    expect(d.level, 1);
    expect(d.suggestDifficultyReport, isTrue,
        reason: 'three rounds at level 1');
    d.record(round(6, 4));
    expect(d.suggestDifficultyReport, isFalse, reason: 'a fair round resets');
    final capped = DifficultyTracker(level: 10);
    expect(capped.record(round(10, 0)), 10);
    expect(DifficultyTracker(level: 50).level, 10);
  });
}
