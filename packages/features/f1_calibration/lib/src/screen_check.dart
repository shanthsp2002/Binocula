/// The physical screen-size check (design D4: "Unknown devices get a
/// computed profile that F1 must confirm"; risk "Android variety").
///
/// The parent lays a bank card on the screen and drags an outline until it
/// matches the card. An ID-1 card is 85.60 by 53.98 mm, so the outline's
/// width in pixels gives pixels per centimetre directly. If that agrees with
/// the platform's report within [confirmTolerance] the platform value is
/// confirmed; otherwise the measured value replaces it.
library;

/// ISO/IEC 7810 ID-1 card width in centimetres.
const double cardWidthCm = 8.560;

/// ISO/IEC 7810 ID-1 card height in centimetres.
const double cardHeightCm = 5.398;

/// Relative difference under which the platform's pixels per centimetre is
/// taken as confirmed.
const double confirmTolerance = 0.03;

/// Plausible pixels-per-centimetre range for a phone or tablet; outside it
/// the input is treated as a mis-drag.
const double minPlausiblePxPerCm = 30;

/// See [minPlausiblePxPerCm].
const double maxPlausiblePxPerCm = 250;

/// Outcome of the check.
final class ScreenCheckResult {
  /// Creates a result.
  const ScreenCheckResult({
    required this.measuredPxPerCm,
    required this.platformPxPerCm,
    required this.deviation,
    required this.platformConfirmed,
  });

  /// Pixels per centimetre from the card outline.
  final double measuredPxPerCm;

  /// The platform's report, for comparison.
  final double platformPxPerCm;

  /// `|measured - platform| / platform`.
  final double deviation;

  /// True if the platform value is within tolerance.
  final bool platformConfirmed;

  /// The value the Core should use.
  double get effectivePxPerCm =>
      platformConfirmed ? platformPxPerCm : measuredPxPerCm;

  /// The value to store as the measured override, or null when the platform
  /// value was confirmed.
  double? get overridePxPerCm => platformConfirmed ? null : measuredPxPerCm;
}

/// Evaluates the check. Throws [ArgumentError] if the outline width implies
/// an implausible density.
ScreenCheckResult evaluateScreenCheck(
    {required double outlineWidthPx, required double platformPxPerCm}) {
  final measured = outlineWidthPx / cardWidthCm;
  if (measured < minPlausiblePxPerCm || measured > maxPlausiblePxPerCm) {
    throw ArgumentError.value(outlineWidthPx, 'outlineWidthPx',
        'implausible screen density ${measured.toStringAsFixed(1)} px/cm');
  }
  final deviation = (measured - platformPxPerCm).abs() / platformPxPerCm;
  return ScreenCheckResult(
    measuredPxPerCm: measured,
    platformPxPerCm: platformPxPerCm,
    deviation: deviation,
    platformConfirmed: deviation <= confirmTolerance,
  );
}

/// The outline's starting width in pixels for [platformPxPerCm], so a correct
/// platform report needs no dragging.
double initialOutlineWidthPx(double platformPxPerCm) =>
    cardWidthCm * platformPxPerCm;
