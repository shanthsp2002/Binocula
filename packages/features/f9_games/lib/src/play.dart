/// A game in play: rounds of placed elements, each drawn to one eye at
/// the contrast the Core set for that eye, with the vignette stage
/// narrowing attention during a round. Deterministic given its random
/// source.
library;

import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';

import 'difficulty.dart';
import 'games.dart';

/// Vignette strength during a round.
const double roundVignetteStrength = 0.35;

/// One placed element for the shell to draw.
final class PlacedElement {
  /// Creates a placement.
  const PlacedElement({
    required this.role,
    required this.eye,
    required this.x,
    required this.y,
    required this.sizeDeg,
    required this.sizePx,
    required this.contrast,
    required this.headingDeg,
  });

  /// Role from the spec.
  final String role;

  /// Which eye draws it.
  final ElementEye eye;

  /// Normalised x in `[0, 1]`.
  final double x;

  /// Normalised y in `[0, 1]`.
  final double y;

  /// Size in degrees after the level's scale.
  final double sizeDeg;

  /// Size in pixels for the current geometry, or null between sessions.
  final double? sizePx;

  /// Contrast to draw at: 1.0 for the amblyopic eye and decoration, the
  /// Core's fellow-eye fraction for the fellow eye.
  final double contrast;

  /// Drift direction.
  final double headingDeg;

  /// JSON for the shell.
  Map<String, Object?> toJson() => <String, Object?>{
        'role': role,
        'eye': eye.name,
        'x': x,
        'y': y,
        'sizeDeg': sizeDeg,
        'sizePx': sizePx,
        'contrast': contrast,
        'headingDeg': headingDeg,
      };
}

/// One round's plan.
final class RoundPlan {
  /// Creates a plan.
  const RoundPlan({
    required this.index,
    required this.params,
    required this.elements,
    required this.durationMs,
  });

  /// Zero-based round number.
  final int index;

  /// Level parameters.
  final LevelParams params;

  /// Everything to draw.
  final List<PlacedElement> elements;

  /// Round length.
  final int durationMs;

  /// Elements for [eye].
  List<PlacedElement> forEye(ElementEye eye) =>
      elements.where((e) => e.eye == eye).toList();
}

/// A game in play within one Core session.
final class GamePlay {
  /// Creates play of [spec] with the Core's [fellowContrast] fraction and
  /// the session [geometry] for pixel sizes; [vignette] is enabled for each
  /// round when the engine still runs it.
  GamePlay(
    this.spec, {
    required this.fellowContrast,
    required this.geometry,
    this.vignette,
    DifficultyTracker? difficulty,
    Random? random,
  })  : difficulty = difficulty ?? DifficultyTracker(),
        _random = random ?? Random() {
    final faults = checkConstruction(spec);
    if (faults.isNotEmpty) {
      throw ArgumentError.value(spec.id, 'spec', 'fails construction: $faults');
    }
  }

  /// The game.
  final GameSpec spec;

  /// Fellow-eye contrast as a fraction, from the session.
  final double fellowContrast;

  /// Session geometry.
  final KitGeometry geometry;

  /// The vignette stage, or null when not available.
  final StageHandle? vignette;

  /// Level tracking.
  final DifficultyTracker difficulty;

  final Random _random;
  final List<RoundResult> _results = <RoundResult>[];
  RoundPlan? _current;

  /// Rounds completed.
  List<RoundResult> get results => List.unmodifiable(_results);

  /// The round in progress, or null.
  RoundPlan? get current => _current;

  /// Starts a round: places elements and narrows the vignette.
  RoundPlan startRound() {
    if (_current != null) throw StateError('a round is in progress');
    final p = paramsFor(difficulty.level);
    final placed = <PlacedElement>[];
    for (final e in spec.elements) {
      final count = switch (e.role) {
        'target' => p.targetsPerRound,
        'hazard' => p.hazardsPerRound,
        _ => 1,
      };
      for (var i = 0; i < count; i++) {
        final sizeDeg = e.sizeDeg * p.sizeScale;
        placed.add(PlacedElement(
          role: e.role,
          eye: e.eye,
          x: e.role == 'background' ? 0.5 : 0.1 + 0.8 * _random.nextDouble(),
          y: e.role == 'background' ? 0.5 : 0.1 + 0.8 * _random.nextDouble(),
          sizeDeg: sizeDeg,
          sizePx: geometry.pxFromDeg(sizeDeg),
          contrast: e.eye == ElementEye.fellow ? fellowContrast : 1.0,
          headingDeg: _random.nextDouble() * 360,
        ));
      }
    }
    final plan = RoundPlan(
      index: _results.length,
      params: p,
      elements: placed,
      durationMs: spec.roundSeconds * 1000,
    );
    _current = plan;
    final v = vignette;
    if (v != null && v.isActive) {
      v.update({'strength': roundVignetteStrength});
    } else if (v != null) {
      v.enable({'strength': roundVignetteStrength});
    }
    return plan;
  }

  /// Ends the round with [result]; returns the level for the next one.
  int endRound(RoundResult result) {
    if (_current == null) throw StateError('no round in progress');
    _results.add(result);
    _current = null;
    vignette?.disable();
    return difficulty.record(result);
  }

  /// Totals so far.
  GameSummary get summary => GameSummary(
        gameId: spec.id,
        rounds: _results.length,
        hits: _results.fold(0, (n, r) => n + r.hits),
        misses: _results.fold(0, (n, r) => n + r.misses),
        hazardsHit: _results.fold(0, (n, r) => n + r.hazardsHit),
        finalLevel: difficulty.level,
        suggestDifficultyReport: difficulty.suggestDifficultyReport,
      );
}

/// Totals for a game within a session.
final class GameSummary {
  /// Creates a summary.
  const GameSummary({
    required this.gameId,
    required this.rounds,
    required this.hits,
    required this.misses,
    required this.hazardsHit,
    required this.finalLevel,
    required this.suggestDifficultyReport,
  });

  /// Parses [toJson].
  factory GameSummary.fromJson(Map<String, Object?> j) => GameSummary(
        gameId: j['gameId']! as String,
        rounds: j['rounds']! as int,
        hits: j['hits']! as int,
        misses: j['misses']! as int,
        hazardsHit: j['hazardsHit']! as int,
        finalLevel: j['finalLevel']! as int,
        suggestDifficultyReport: j['suggestDifficultyReport']! as bool,
      );

  /// Which game.
  final String gameId;

  /// Rounds played.
  final int rounds;

  /// Targets collected.
  final int hits;

  /// Targets missed.
  final int misses;

  /// Hazards touched.
  final int hazardsHit;

  /// Level reached.
  final int finalLevel;

  /// The parent should be shown the Core's difficulty report.
  final bool suggestDifficultyReport;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'gameId': gameId,
        'rounds': rounds,
        'hits': hits,
        'misses': misses,
        'hazardsHit': hazardsHit,
        'finalLevel': finalLevel,
        'suggestDifficultyReport': suggestDifficultyReport,
      };
}
