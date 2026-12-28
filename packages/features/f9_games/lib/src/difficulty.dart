/// Performance-aware difficulty: the game, not the dose, adapts. Targets
/// shrink and speed up as the child succeeds and ease off when they
/// struggle. Contrast is never touched here: that is the Core's ramp,
/// changed only by its daily rule and the clinician (D3, D6).
library;

/// Difficulty levels.
const int minLevel = 1;

/// Hardest level.
const int maxLevel = 10;

/// Round success rate at or above which the level rises.
const double levelUpRate = 0.8;

/// Round success rate below which the level falls.
const double levelDownRate = 0.5;

/// Rounds at the lowest level below [levelDownRate] before the game
/// suggests the parent report difficulty to the Core.
const int struggleRoundsForSuggestion = 3;

/// What one level means on screen.
final class LevelParams {
  /// Creates level parameters.
  const LevelParams({
    required this.level,
    required this.sizeScale,
    required this.speedDegPerSecond,
    required this.targetsPerRound,
    required this.hazardsPerRound,
  });

  /// The level.
  final int level;

  /// Multiplier on each element's nominal size (1.0 at level 1).
  final double sizeScale;

  /// Target drift speed.
  final double speedDegPerSecond;

  /// Targets in a round.
  final int targetsPerRound;

  /// Hazards in a round.
  final int hazardsPerRound;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'level': level,
        'sizeScale': sizeScale,
        'speedDegPerSecond': speedDegPerSecond,
        'targetsPerRound': targetsPerRound,
        'hazardsPerRound': hazardsPerRound,
      };
}

/// Parameters for [level]: size falls from 1.0 to 0.55, speed rises from
/// 2 to 11 degrees a second, counts rise.
LevelParams paramsFor(int level) {
  final l = level.clamp(minLevel, maxLevel);
  final t = (l - 1) / (maxLevel - 1);
  return LevelParams(
    level: l,
    sizeScale: 1.0 - 0.45 * t,
    speedDegPerSecond: 2.0 + 9.0 * t,
    targetsPerRound: 6 + (6 * t).round(),
    hazardsPerRound: 1 + (4 * t).round(),
  );
}

/// The result of one round.
final class RoundResult {
  /// Creates a result.
  const RoundResult({
    required this.hits,
    required this.misses,
    required this.hazardsHit,
    required this.durationMs,
  });

  /// Targets collected.
  final int hits;

  /// Targets missed.
  final int misses;

  /// Hazards touched.
  final int hazardsHit;

  /// Round length.
  final int durationMs;

  /// Hits over targets, hazards counting against; 0 with no targets.
  double get successRate {
    final total = hits + misses;
    if (total == 0) return 0;
    return ((hits - hazardsHit) / total).clamp(0.0, 1.0);
  }

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'hits': hits,
        'misses': misses,
        'hazardsHit': hazardsHit,
        'durationMs': durationMs,
      };
}

/// Tracks the level across rounds.
final class DifficultyTracker {
  /// Starts at [level].
  DifficultyTracker({int level = minLevel})
      : _level = level.clamp(minLevel, maxLevel);

  int _level;
  int _struggleRounds = 0;

  /// Current level.
  int get level => _level;

  /// Rounds in a row at level 1 below [levelDownRate].
  int get struggleRounds => _struggleRounds;

  /// True when the child has struggled at the lowest level for
  /// [struggleRoundsForSuggestion] rounds: the parent is shown the Core's
  /// difficulty report, which is the one path that lowers contrast.
  bool get suggestDifficultyReport =>
      _struggleRounds >= struggleRoundsForSuggestion;

  /// Applies [r] and returns the new level.
  int record(RoundResult r) {
    final rate = r.successRate;
    if (rate >= levelUpRate) {
      _level = (_level + 1).clamp(minLevel, maxLevel);
      _struggleRounds = 0;
    } else if (rate < levelDownRate) {
      if (_level == minLevel) {
        _struggleRounds++;
      } else {
        _level--;
        _struggleRounds = 0;
      }
    } else {
      _struggleRounds = 0;
    }
    return _level;
  }
}
