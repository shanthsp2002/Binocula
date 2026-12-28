/// Optotypes and their sizing (design: "uses Geometry for letter sizing on
/// any screen"; requirement C9).
///
/// A logMAR 0.0 optotype (6/6, 20/20) subtends 5 minutes of arc overall
/// with a stroke of 1 minute; each 0.1 logMAR line is 10^0.1 larger. With
/// pixels per degree from the Kit's optics formula at the test distance,
/// every size here is exact on any device the Core knows.
library;

import 'dart:math' as math;

import 'package:binocula_kit/binocula_kit.dart';

/// Symbol sets for children. LEA symbols for about 3 to 5 years; HOTV
/// letters from about 5. Both are matched by pointing at a card, so the
/// child need not name anything.
enum SymbolSet {
  /// House, apple, circle, square.
  lea(['house', 'apple', 'circle', 'square']),

  /// H, O, T, V.
  hotv(['H', 'O', 'T', 'V']);

  const SymbolSet(this.symbols);

  /// The four symbols.
  final List<String> symbols;

  /// The set for a child of [ageYears].
  static SymbolSet forAge(int ageYears) =>
      ageYears < 5 ? SymbolSet.lea : SymbolSet.hotv;
}

/// Largest line tested (6/60, 20/200).
const double maxLogMar = 1.0;

/// Smallest line in the chart (6/3, 20/10).
const double minLogMar = -0.3;

/// One line.
const double lineStep = 0.1;

/// Letter-by-letter credit: five symbols a line.
const double perSymbolLogMar = 0.02;

/// Symbols on a full line.
const int symbolsPerLine = 5;

/// Thinnest stroke rendered faithfully enough to test with, in device
/// pixels. Anti-aliasing blurs thinner strokes and inflates the result.
const double minStrokePx = 2.0;

/// Crowding bars sit this fraction of the optotype size away (the LEA and
/// HOTV crowded convention), because amblyopic acuity is crowding
/// sensitive and an isolated symbol overestimates it.
const double crowdingGapFraction = 0.5;

/// Overall optotype height in minutes of arc at [logMar].
double arcminAt(double logMar) => 5.0 * math.pow(10.0, logMar).toDouble();

/// Overall height in pixels at [logMar] for [pxPerDeg].
double sizePxAt(double logMar, double pxPerDeg) =>
    pxPerDeg * arcminAt(logMar) / 60.0;

/// Stroke width in pixels at [logMar].
double strokePxAt(double logMar, double pxPerDeg) =>
    sizePxAt(logMar, pxPerDeg) / 5.0;

/// The smallest line, on the 0.1 grid, whose stroke is at least
/// [minStrokePx] at [pxPerDeg]; never below [minLogMar]. Lines below it
/// are not shown.
double floorLogMarFor(double pxPerDeg) {
  // stroke = pxPerDeg * 5 * 10^L / 60 / 5 = pxPerDeg * 10^L / 60.
  final exact = math.log(minStrokePx * 60.0 / pxPerDeg) / math.ln10;
  final grid = (exact / lineStep).ceil() * lineStep;
  return math.max(minLogMar, double.parse(grid.toStringAsFixed(1)));
}

/// Pixels per degree at the test distance for a screen of [pxPerCm].
double testPxPerDeg(double pxPerCm, double testDistanceCm) =>
    pxPerDegAt(pxPerCm, testDistanceCm);

/// What the shell draws for one presentation.
final class OptotypeSpec {
  /// Creates a spec.
  const OptotypeSpec({
    required this.symbols,
    required this.set,
    required this.logMar,
    required this.sizePx,
    required this.strokePx,
    required this.crowded,
    required this.crowdingGapPx,
    required this.spacingPx,
  });

  /// The symbols in order (one, or a full line).
  final List<String> symbols;

  /// Which set they belong to.
  final SymbolSet set;

  /// The line.
  final double logMar;

  /// Overall height in device pixels.
  final double sizePx;

  /// Stroke width in device pixels.
  final double strokePx;

  /// Draw crowding bars.
  final bool crowded;

  /// Gap between symbol and bars, in pixels.
  final double crowdingGapPx;

  /// Centre-to-centre spacing on a line: one symbol width plus gap.
  final double spacingPx;

  /// JSON for the shell.
  Map<String, Object?> toJson() => <String, Object?>{
        'symbols': symbols,
        'set': set.name,
        'logMar': logMar,
        'sizePx': sizePx,
        'strokePx': strokePx,
        'crowded': crowded,
        'crowdingGapPx': crowdingGapPx,
        'spacingPx': spacingPx,
      };
}

/// Builds the spec for [symbols] at [logMar].
OptotypeSpec specFor(
    List<String> symbols, SymbolSet set, double logMar, double pxPerDeg,
    {required bool crowded}) {
  final size = sizePxAt(logMar, pxPerDeg);
  final gap = crowded ? size * crowdingGapFraction : size;
  return OptotypeSpec(
    symbols: symbols,
    set: set,
    logMar: logMar,
    sizePx: size,
    strokePx: size / 5.0,
    crowded: crowded,
    crowdingGapPx: size * crowdingGapFraction,
    spacingPx: size + gap,
  );
}
