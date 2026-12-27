/// Viewing distance from the pinhole camera model (design F4 method: "on
/// phones, distance measurement is the first job").
///
/// With focal length `f` in pixels and the child's interpupillary distance
/// `IPD` in centimetres, a measured pupil spacing of `p` pixels means the
/// eyes are `f * IPD / p` centimetres from the camera. The camera sits at
/// the screen edge, so this is the eye-to-screen distance to within a
/// centimetre, which is inside the Core's 15 percent tolerance band.
///
/// The child's IPD is not measured; it is taken from the age table below
/// (population means, children 3 to 12). A 3 mm error in IPD is a 5 percent
/// error in distance, acceptable for nudging and for pixels per degree.
library;

import 'camera.dart';

/// Mean interpupillary distance in centimetres by age in years, 3 to 12,
/// from paediatric anthropometric tables (rounded to the millimetre).
const Map<int, double> ipdCmByAge = <int, double>{
  3: 4.9,
  4: 5.0,
  5: 5.1,
  6: 5.2,
  7: 5.3,
  8: 5.4,
  9: 5.5,
  10: 5.6,
  11: 5.7,
  12: 5.8,
};

/// IPD for [ageYears], clamped to the table's range.
double ipdCmForAge(int ageYears) => ipdCmByAge[ageYears.clamp(3, 12)]!;

/// Distances outside this range are discarded as detector noise.
const double minPlausibleCm = 10.0;

/// Upper bound of plausible viewing distance.
const double maxPlausibleCm = 150.0;

/// Estimates distance from observations.
final class DistanceEstimator {
  /// Creates an estimator for a child with [ipdCm] and camera [intrinsics].
  const DistanceEstimator({required this.ipdCm, required this.intrinsics});

  /// The child's interpupillary distance.
  final double ipdCm;

  /// The camera.
  final CameraIntrinsics intrinsics;

  /// Distance in centimetres for [o], or null when no face, no pupil
  /// spacing, or an implausible result.
  double? estimate(FaceObservation o) {
    final p = o.interpupillaryPx;
    if (!o.facePresent || p == null || p <= 0) {
      return null;
    }
    final cm = intrinsics.focalLengthPx * ipdCm / p;
    if (cm < minPlausibleCm || cm > maxPlausibleCm) {
      return null;
    }
    return cm;
  }

  /// Inverse: pupil spacing in pixels at [distanceCm] (for tests and the
  /// calibration illustration).
  double pupilPxAt(double distanceCm) =>
      intrinsics.focalLengthPx * ipdCm / distanceCm;
}
