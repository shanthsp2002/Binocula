/// The formulas of `Specs/devices/README.md`, as pure Dart.
///
/// This is the runtime twin of `tools/devices/generate_profiles.py`. The
/// unit test in `test/geometry/calculator_test.dart` feeds every row of
/// `display_profiles.json` through [computeDeviceNumbers] and requires the
/// same numbers to the generator's rounding, so the two can never drift.
library;

import 'dart:math' as math;

import 'therapy_geometry.dart';

/// Degrees to radians.
const double _deg = math.pi / 180.0;

/// Centimetres per inch.
const double inchCm = 2.54;

/// `pxPerDeg = pxPerCm * 2 * d * tan(0.5 deg)`.
double pxPerDegAt(double pxPerCm, double distanceCm) =>
    pxPerCm * 2.0 * distanceCm * math.tan(0.5 * _deg);

/// `fieldDeg = 2 * atan(L / (2 d))`.
double fieldDegOf(double lengthCm, double distanceCm) =>
    2.0 * math.atan(lengthCm / (2.0 * distanceCm)) / _deg;

/// Everything the generator derives for one device, unrounded.
final class DeviceNumbers {
  /// Creates the result; see [computeDeviceNumbers].
  const DeviceNumbers({
    required this.ppi,
    required this.pxPerCm,
    required this.widthCm,
    required this.heightCm,
    required this.landscapePx,
    required this.defaultDistanceCm,
    required this.toleranceDistanceCm,
    required this.allowedDistanceCm,
    required this.pxPerDegAtDefault,
    required this.horizontalFieldDeg,
    required this.verticalFieldDeg,
    required this.maskFeaturePx,
    required this.maskSoftEdgePx,
    required this.maskFeatureCountEstimate,
    required this.blurRadiusPx,
    required this.blurSigmaPx,
    required this.therapyBlockedReasons,
  });

  /// Pixels per inch from the diagonal (null when only pxPerCm was known).
  final double? ppi;

  /// Pixels per centimetre.
  final double pxPerCm;

  /// Physical width in landscape.
  final double widthCm;

  /// Physical height in landscape.
  final double heightCm;

  /// `[long, short]` pixel size.
  final List<int> landscapePx;

  /// Form-factor default distance.
  final double defaultDistanceCm;

  /// `[closest, farthest]` tolerance band around the default.
  final List<double> toleranceDistanceCm;

  /// `[closest, farthest]` distances satisfying every constraint.
  final List<double> allowedDistanceCm;

  /// Pixels per degree at the default distance.
  final double pxPerDegAtDefault;

  /// Horizontal field at the default distance.
  final double horizontalFieldDeg;

  /// Vertical field at the default distance.
  final double verticalFieldDeg;

  /// Mask feature size at the default distance.
  final double maskFeaturePx;

  /// Mask soft edge at the default distance.
  final double maskSoftEdgePx;

  /// Rough number of features that fit at the target coverage.
  final int maskFeatureCountEstimate;

  /// Blur radius at the default distance.
  final double blurRadiusPx;

  /// Blur sigma at the default distance.
  final double blurSigmaPx;

  /// Empty when therapy is allowed.
  final List<String> therapyBlockedReasons;

  /// True when no reason blocks therapy.
  bool get therapyAllowed => therapyBlockedReasons.isEmpty;
}

/// Rounds like Python's `round(x, decimals)` (the generator's `r()` helper):
/// round half to even on the scaled value. Python decides ties on the exact
/// binary value, which is what scaling by a power of ten and comparing the
/// fractional part reproduces here for the magnitudes in use.
double roundTo(double x, int decimals) {
  final f = math.pow(10, decimals).toDouble();
  final scaled = x * f;
  final floor = scaled.floorToDouble();
  final frac = scaled - floor;
  double result;
  if (frac > 0.5) {
    result = floor + 1;
  } else if (frac < 0.5) {
    result = floor;
  } else {
    result = floor % 2 == 0 ? floor : floor + 1;
  }
  return result / f;
}

/// Computes the device numbers from physical facts.
///
/// Give either [diagonalInches] (known device, from `devices.csv`) or
/// [pxPerCmOverride] (unknown device, from the platform). [landscapePx] is
/// `[long, short]`. Reasons are worded exactly as the generator words them,
/// so a profile's `therapyBlockedReasons` can be compared verbatim.
DeviceNumbers computeDeviceNumbers({
  required TherapyGeometry geometry,
  required String formFactor,
  required List<int> landscapePx,
  double? diagonalInches,
  double? pxPerCmOverride,
}) {
  if ((diagonalInches == null) == (pxPerCmOverride == null)) {
    throw ArgumentError(
        'give exactly one of diagonalInches or pxPerCmOverride');
  }
  final longPx = math.max(landscapePx[0], landscapePx[1]);
  final shortPx = math.min(landscapePx[0], landscapePx[1]);
  double? ppi;
  final double pxPerCm;
  if (diagonalInches != null) {
    ppi = math.sqrt(longPx * longPx + shortPx * shortPx) / diagonalInches;
    pxPerCm = ppi / inchCm;
  } else {
    pxPerCm = pxPerCmOverride!;
  }
  final widthCm = longPx / pxPerCm;
  final heightCm = shortPx / pxPerCm;
  final d = geometry.defaultDistanceCm[formFactor];
  if (d == null) {
    throw ArgumentError.value(formFactor, 'formFactor', 'unknown form factor');
  }
  final tol = geometry.toleranceFraction;
  final ppd = pxPerDegAt(pxPerCm, d);
  final hfov = fieldDegOf(widthCm, d);
  final vfov = fieldDegOf(heightCm, d);
  final mask = geometry.mask;
  final blur = geometry.blur;
  final maskPx = mask.featureSizeDeg * ppd;
  final softPx = mask.softEdgeDeg * ppd;
  final blurR = blur.radiusDeg * ppd;
  final blurS = blur.sigmaDeg * ppd;
  final featureArea = math.pi / 4.0 * maskPx * maskPx;
  final nFeatures = featureArea == 0
      ? 0
      : (mask.coverageFraction * longPx * shortPx / featureArea).truncate();

  final dFarField =
      widthCm / (2.0 * math.tan(geometry.minHorizontalFieldDeg * _deg / 2.0));
  final dNearField =
      widthCm / (2.0 * math.tan(geometry.maxHorizontalFieldDeg * _deg / 2.0));
  final pxPerCmDeg = pxPerCm * 2.0 * math.tan(0.5 * _deg) * mask.featureSizeDeg;
  final dNearFeature = mask.minFeaturePx / pxPerCmDeg;
  final dFarFeature = mask.maxFeaturePx / pxPerCmDeg;
  final dClosest = math.max(dNearField, dNearFeature);
  final dFarthest = math.min(dFarField, dFarFeature);

  final reasons = <String>[];
  final diagonal = diagonalInches ??
      math.sqrt(widthCm * widthCm + heightCm * heightCm) / inchCm;
  if (diagonal < geometry.minDiagonalInches) {
    reasons.add(
        'diagonal ${_py(diagonal)} in below ${_py(geometry.minDiagonalInches)} in floor');
  }
  if (hfov < geometry.minHorizontalFieldDeg) {
    reasons.add(
        'horizontal field ${_py(roundTo(hfov, 1))} deg below ${_py(geometry.minHorizontalFieldDeg)} deg at ${_py(d)} cm');
  }
  if (maskPx < mask.minFeaturePx) {
    reasons.add(
        'mask feature ${_py(roundTo(maskPx, 1))} px below ${_py(mask.minFeaturePx)} px');
  }
  if (blurR < blur.minRadiusPx) {
    reasons.add(
        'blur radius ${_py(roundTo(blurR, 1))} px below ${_py(blur.minRadiusPx)} px');
  }
  if (dClosest > dFarthest) {
    reasons.add('no viewing distance satisfies all constraints');
  }
  if (!(dClosest <= d && d <= dFarthest)) {
    reasons.add(
        'default distance ${_py(d)} cm outside allowed range [${_py(roundTo(dClosest, 1))}, ${_py(roundTo(dFarthest, 1))}]');
  }

  return DeviceNumbers(
    ppi: ppi,
    pxPerCm: pxPerCm,
    widthCm: widthCm,
    heightCm: heightCm,
    landscapePx: [longPx, shortPx],
    defaultDistanceCm: d,
    toleranceDistanceCm: [roundTo(d * (1 - tol), 1), roundTo(d * (1 + tol), 1)],
    allowedDistanceCm: [dClosest, dFarthest],
    pxPerDegAtDefault: ppd,
    horizontalFieldDeg: hfov,
    verticalFieldDeg: vfov,
    maskFeaturePx: maskPx,
    maskSoftEdgePx: softPx,
    maskFeatureCountEstimate: nFeatures,
    blurRadiusPx: blurR,
    blurSigmaPx: blurS,
    therapyBlockedReasons: reasons,
  );
}

/// Formats a number the way Python prints it in the generator's reason
/// strings: integers from JSON stay integers (`24`), floats keep one
/// decimal (`35.0`, `19.7`).
String _py(num x) {
  if (x is int) return x.toString();
  if (x == x.truncateToDouble() && x.abs() < 1e15) {
    return '${x.truncate()}.0';
  }
  return x.toString();
}

/// Brightness fraction for a luminance target, clamped to 1.
double brightnessFraction(double targetNits, double deviceMaxNits) =>
    math.min(1.0, targetNits / deviceMaxNits);
