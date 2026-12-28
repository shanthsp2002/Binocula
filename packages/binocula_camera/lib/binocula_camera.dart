/// Dart interface to the native camera plugin (design section 5.5).
///
/// The plugin runs the on-device face and landmark detector (ML Kit Face
/// Detection and MediaPipe Face Landmarker on both platforms, ARKit on
/// TrueDepth devices) and hands Dart numbers only, at most a dozen per
/// frame. The API shape enforces the privacy rule: there is no method that
/// returns image data, so no feature can obtain a frame, and every
/// measurement is relative or normalised so none can be used to
/// reconstruct one.
///
/// The numbers are exactly those feature F4 consumes through its
/// `FaceSource` (f4_gaze/lib/src/camera.dart), so the app's adapter is a
/// one-to-one mapping. Distance is not estimated here: F4 computes it from
/// the interpupillary pixel distance, the intrinsics and its age table, and
/// owns calibration and smoothing. The plugin stays thin.
library;

/// One processed camera frame, numbers only. When [facePresent] is false
/// every measurement is null.
final class FaceSample {
  /// Creates a sample.
  const FaceSample({
    required this.tMonoMs,
    required this.facePresent,
    required this.confidence,
    this.interpupillaryPx,
    this.faceCenterX,
    this.faceCenterY,
    this.irisOffsetX,
    this.irisOffsetY,
    this.headYawDeg,
    this.headPitchDeg,
  });

  /// A frame with no face.
  const FaceSample.noFace(this.tMonoMs)
      : facePresent = false,
        confidence = 1.0,
        interpupillaryPx = null,
        faceCenterX = null,
        faceCenterY = null,
        irisOffsetX = null,
        irisOffsetY = null,
        headYawDeg = null,
        headPitchDeg = null;

  /// Monotonic time of the frame, the platform's monotonic clock in
  /// milliseconds (the same clock the Core's `monotonicMs` reads).
  final int tMonoMs;

  /// Exactly one face detected.
  final bool facePresent;

  /// Detector confidence in `[0, 1]`; landmark quality when a face is
  /// present, 1.0 for a confident "no face".
  final double confidence;

  /// Distance between the pupil centres in pixels of the frame the
  /// [CameraIntrinsics] describe. F4's only input to distance.
  final double? interpupillaryPx;

  /// Face centre in the frame, normalised `[0, 1]` left to right.
  final double? faceCenterX;

  /// Face centre in the frame, normalised `[0, 1]` top to bottom.
  final double? faceCenterY;

  /// Mean iris offset from the eye-socket centre, horizontal, as a fraction
  /// of eye width in `[-0.5, 0.5]`. The main gaze feature. Null when the
  /// device has no iris landmarks ([BinoculaCamera.supportsGaze] false).
  final double? irisOffsetX;

  /// Vertical iris offset as a fraction of eye height in `[-0.5, 0.5]`.
  final double? irisOffsetY;

  /// Head yaw in degrees, positive turned to the camera's right.
  final double? headYawDeg;

  /// Head pitch in degrees, positive looking up.
  final double? headPitchDeg;
}

/// Fixed numbers about the front camera for the frames the samples refer
/// to. The platform reports a focal length where it has one (iOS camera
/// intrinsics, Android `LENS_INTRINSIC_CALIBRATION`); otherwise the plugin
/// derives it from the horizontal field of view as `(width / 2) / tan(fov
/// / 2)`, which F4 also knows how to do.
final class CameraIntrinsics {
  /// Creates intrinsics.
  const CameraIntrinsics({
    required this.focalLengthPx,
    required this.frameWidthPx,
    required this.frameHeightPx,
  });

  /// Focal length in pixels of the processed frame.
  final double focalLengthPx;

  /// Processed frame width in pixels.
  final int frameWidthPx;

  /// Processed frame height in pixels.
  final int frameHeightPx;
}

/// The camera plugin contract.
abstract interface class BinoculaCamera {
  /// Whether the device can estimate gaze (TrueDepth or iris landmarks),
  /// as opposed to presence and distance only. When false, samples carry
  /// null iris offsets and F4 runs its presence-only fallback.
  Future<bool> supportsGaze();

  /// Starts the front camera and the tracker. Requires camera permission,
  /// which the calling feature must have obtained with its own consent
  /// flow. Resolves once [intrinsics] is known.
  Future<void> start();

  /// Stops the camera. Frames are never retained.
  Future<void> stop();

  /// The camera numbers for this run; valid after [start].
  CameraIntrinsics get intrinsics;

  /// Samples while running, at up to 30 Hz.
  Stream<FaceSample> get samples;
}
