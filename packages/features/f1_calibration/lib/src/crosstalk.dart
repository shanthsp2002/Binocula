/// The crosstalk model: from what the parent can see through each filter
/// to the leak fractions, and from the leaks to the compensation matrix the
/// encoder applies (design D7, RENDER.md section 5 "calibrationMatrix").
///
/// **Measurement.** Through the red filter, the eye should see only the red
/// channel. A green patch that is still visible means green light leaks
/// through the filter. The flow shows a staircase of patch intensities
/// ([patchLevels], gamma-encoded) for each leaking channel and the parent taps
/// the faintest one they can see. A patch is detectable when the leaked
/// luminance reaches [detectionThreshold] of the channel's maximum, so with
/// `L(v) = v ^ gamma`:
///
/// `leak = detectionThreshold / L(faintestVisible)`.
///
/// Nothing visible means `leak <= detectionThreshold`, recorded as zero.
///
/// **Compensation.** Let the display emit `(R, G, B)`. The red-filter eye
/// perceives `R + gR G + bR B` and the other eye perceives
/// `wG G + wB B + rC R` (with `wG + wB = 1`, the Rec. 709 weights of green
/// and blue renormalised). The encoder emits `R = A` (red-eye image) and
/// `G = B = F` (fellow image). Pre-subtracting the leaks,
///
/// `R' = A - gR F - bR F`, `G' = B' = F - rC A`,
///
/// leaves each eye with `(1 - (gR + bR) rC)` times its own image and none of
/// the other's; dividing by that factor restores unit gain. In matrix form,
/// row-major, applied to `(R, G, B)`:
///
/// ```text
/// s * [ 1   -gR  -bR ]
///     [ -rC  1    0  ]      s = 1 / (1 - (gR + bR) * rC)
///     [ -rC  0    1  ]
/// ```
///
/// Negative outputs are clamped to zero by the engine, so very dark areas of
/// one image lose a little of the other's leak compensation; this is the
/// accepted cost of subtractive compensation on an emissive display.
library;

import 'dart:math' as math;

import 'package:binocula_kit/binocula_kit.dart';

/// Gamma used to convert patch intensities to relative luminance.
const double displayGamma = 2.2;

/// Leaked luminance, as a fraction of a channel's maximum, at which a patch
/// against black becomes visible in a dim room.
const double detectionThreshold = 0.01;

/// A leak fraction above this means the glasses are unsuitable: the
/// compensation would remove too much of the picture.
const double unsuitableLeak = 0.30;

/// Patch intensities shown to the parent, faintest first (gamma-encoded
/// fractions of full channel drive).
const List<double> patchLevels = <double>[
  0.05, 0.10, 0.15, 0.20, 0.25, 0.30, 0.35, 0.40, 0.45, 0.50, //
  0.55, 0.60, 0.65, 0.70, 0.75, 0.80, 0.85, 0.90, 0.95, 1.00,
];

/// Rec. 709 weights of green and blue renormalised to sum to one; how the
/// cyan-filter eye weighs the two channels it receives.
const double greenWeight = 0.7152 / (0.7152 + 0.0722);

/// See [greenWeight].
const double blueWeight = 0.0722 / (0.7152 + 0.0722);

/// Relative luminance of a gamma-encoded intensity in [0, 1].
double luminanceOf(double intensity) =>
    intensity <= 0 ? 0 : math.pow(intensity, displayGamma).toDouble();

/// Converts the parent's answer for one channel into a leak fraction.
///
/// [faintestVisibleIndex] indexes [patchLevels]; null means no patch was
/// visible. The result is clamped to `[0, 1]`.
double leakFromThreshold(int? faintestVisibleIndex) {
  if (faintestVisibleIndex == null) return 0;
  final v = patchLevels[faintestVisibleIndex];
  final leak = detectionThreshold / luminanceOf(v);
  return leak > 1 ? 1 : leak;
}

/// The index into [patchLevels] of the faintest patch a filter with [leak]
/// lets through, or null if none would be visible. The inverse of
/// [leakFromThreshold]; used by tests and by the simulator in the flow's
/// preview.
int? thresholdFromLeak(double leak) {
  if (leak <= detectionThreshold) return null;
  for (var i = 0; i < patchLevels.length; i++) {
    if (leak * luminanceOf(patchLevels[i]) >= detectionThreshold) return i;
  }
  return null;
}

/// Leak fractions measured for one pair of glasses on one display.
final class CrosstalkMeasurement {
  /// Creates a measurement.
  const CrosstalkMeasurement({
    required this.greenThroughRed,
    required this.blueThroughRed,
    required this.redThroughOther,
  });

  /// Fraction of green reaching the red-filter eye.
  final double greenThroughRed;

  /// Fraction of blue reaching the red-filter eye.
  final double blueThroughRed;

  /// Fraction of red reaching the cyan or blue-filter eye.
  final double redThroughOther;

  /// Total leak into the red-filter eye.
  double get intoRedEye => greenThroughRed + blueThroughRed;

  /// The largest single leak; what `measuredCrosstalk` reports.
  double get maxLeak => math.max(intoRedEye, redThroughOther);

  /// True if any leak exceeds [unsuitableLeak].
  bool get unsuitable =>
      intoRedEye > unsuitableLeak || redThroughOther > unsuitableLeak;

  /// True if a compensation matrix exists: the product of the two eyes'
  /// leaks must stay below one, or the subtraction feeds back on itself.
  /// Glasses that fail this are always [unsuitable].
  bool get compensable => 1 - intoRedEye * redThroughOther > 0;

  /// What the red-filter eye perceives of display output [rgb].
  double perceivedByRedEye(List<double> rgb) =>
      rgb[0] + greenThroughRed * rgb[1] + blueThroughRed * rgb[2];

  /// What the other eye perceives of display output [rgb].
  double perceivedByOtherEye(List<double> rgb) =>
      greenWeight * rgb[1] + blueWeight * rgb[2] + redThroughOther * rgb[0];

  /// The compensation matrix (row-major 3x3) derived in the library comment.
  /// Returns the identity when there is no leak.
  Matrix3 compensationMatrix() {
    final a = intoRedEye;
    final c = redThroughOther;
    final denominator = 1 - a * c;
    if (!compensable) {
      throw StateError('leaks too large to compensate: $a, $c');
    }
    final s = 1 / denominator;
    return <double>[
      s, -greenThroughRed * s, -blueThroughRed * s, //
      -c * s, s, 0, //
      -c * s, 0, s,
    ];
  }

  /// JSON form for storage.
  Map<String, Object?> toJson() => <String, Object?>{
        'greenThroughRed': greenThroughRed,
        'blueThroughRed': blueThroughRed,
        'redThroughOther': redThroughOther,
      };

  /// Parses [toJson].
  static CrosstalkMeasurement fromJson(Map<String, Object?> j) =>
      CrosstalkMeasurement(
        greenThroughRed: (j['greenThroughRed']! as num).toDouble(),
        blueThroughRed: (j['blueThroughRed']! as num).toDouble(),
        redThroughOther: (j['redThroughOther']! as num).toDouble(),
      );
}

/// Multiplies a row-major 3x3 [m] by column vector [v].
List<double> applyMatrix3(Matrix3 m, List<double> v) => <double>[
      m[0] * v[0] + m[1] * v[1] + m[2] * v[2],
      m[3] * v[0] + m[4] * v[1] + m[5] * v[2],
      m[6] * v[0] + m[7] * v[1] + m[8] * v[2],
    ];

/// Clamps each component to `[0, 1]`, as the engine does after the matrix.
List<double> clampRgb(List<double> v) =>
    v.map((x) => x < 0 ? 0.0 : (x > 1 ? 1.0 : x)).toList();
