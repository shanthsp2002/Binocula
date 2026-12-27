/// Sensor sample types and the `presence`, `gaze` and `distance` capability
/// interfaces (KIT-1.0.md section 6), plus the geometry converter a feature
/// reaches through `context.geometry`.
///
/// Samples are numbers only: no image data ever crosses this boundary
/// (design section 10, threat model). Positions are normalised to the
/// therapy viewport, (0,0) top-left and (1,1) bottom-right, and times are
/// on the monotonic clock in milliseconds.
library;

/// One gaze estimate.
final class GazeSample {
  /// Creates a sample.
  const GazeSample(
      {required this.x,
      required this.y,
      required this.onScreen,
      required this.confidence,
      required this.tMonoMs});

  /// Normalised x; may fall outside 0 to 1 when the gaze leaves the screen.
  final double x;

  /// Normalised y.
  final double y;

  /// True when the gaze is judged to be on the viewport.
  final bool onScreen;

  /// 0 to 1.
  final double confidence;

  /// Monotonic time.
  final int tMonoMs;
}

/// One viewing-distance estimate.
final class DistanceSample {
  /// Creates a sample.
  const DistanceSample(
      {required this.distanceCm,
      required this.confidence,
      required this.tMonoMs});

  /// Eye-to-screen distance in centimetres.
  final double distanceCm;

  /// 0 to 1; the Core ignores samples under 0.5.
  final double confidence;

  /// Monotonic time.
  final int tMonoMs;
}

/// The `presence` capability.
abstract interface class PresenceProvider {
  /// Emits on every change of whether a face is in view.
  Stream<bool> get facePresent;
}

/// The `gaze` capability.
abstract interface class GazeProvider {
  /// Gaze estimates while a calibrated model is available.
  Stream<GazeSample> get gazeSamples;

  /// Estimated accuracy of the current model in degrees, or null when no
  /// model is in force.
  double? get accuracyDeg;
}

/// The `distance` capability.
abstract interface class DistanceProvider {
  /// Distance estimates while a face is in view.
  Stream<DistanceSample> get distanceSamples;
}

/// Degrees-to-pixels conversion for the session on screen, from the Core
/// (`context.geometry`). Features reason in degrees of visual angle and
/// convert at the last moment, so one feature serves every screen.
abstract interface class KitGeometry {
  /// Pixels per degree at the current viewing distance, or null when no
  /// session is on screen.
  double? get pxPerDeg;

  /// Converts [degrees] at the current distance; null when [pxPerDeg] is.
  double? pxFromDeg(double degrees);

  /// Emits the new value whenever the Core changes pixels per degree.
  Stream<double> get changes;
}
