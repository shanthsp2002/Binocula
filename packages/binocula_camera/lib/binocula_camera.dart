/// Dart interface to the native camera plugin (design section 5.5).
///
/// The plugin processes frames in memory on the device and hands Dart numbers
/// only. The API shape enforces the privacy rule: there is no method that
/// returns image data, so no feature can obtain a frame.
library;

/// One sample from the face tracker, at up to 30 Hz.
final class FaceSample {
  /// Creates a sample.
  const FaceSample({
    required this.timestampMs,
    required this.facePresent,
    required this.confidence,
    this.distanceCm,
    this.gazeX,
    this.gazeY,
  });

  /// Monotonic time of the camera frame.
  final int timestampMs;

  /// True if exactly one face is detected.
  final bool facePresent;

  /// Tracker confidence in [0, 1].
  final double confidence;

  /// Estimated eye-to-screen distance in centimetres, if available.
  final double? distanceCm;

  /// Gaze point in normalised screen coordinates, if available.
  final double? gazeX;

  /// Gaze point in normalised screen coordinates, if available.
  final double? gazeY;
}

/// The camera plugin contract.
abstract interface class BinoculaCamera {
  /// Whether the device can estimate gaze (TrueDepth or iris landmarks),
  /// as opposed to presence and distance only.
  Future<bool> supportsGaze();

  /// Starts the front camera and the tracker. Requires camera permission,
  /// which the calling feature must have obtained with its own consent flow.
  Future<void> start();

  /// Stops the camera. Frames are never retained.
  Future<void> stop();

  /// Samples while running.
  Stream<FaceSample> get samples;
}
