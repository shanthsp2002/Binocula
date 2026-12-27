/// The boundary with the camera plugin (design section 10, threat model T3):
/// what crosses it is a handful of numbers per frame, never pixels.
///
/// The app's platform code runs the on-device face and landmark detector
/// (Vision on iOS, ML Kit on Android) and hands this feature one
/// [FaceObservation] per processed frame. The feature never sees the image,
/// and nothing here can be used to reconstruct one: eye corner positions
/// and iris offsets are relative, normalised to the frame.
library;

/// One processed camera frame, numbers only.
final class FaceObservation {
  /// Creates an observation. When [facePresent] is false the other
  /// measurements are null.
  const FaceObservation({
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

  /// An absent face.
  const FaceObservation.noFace(this.tMonoMs)
      : facePresent = false,
        confidence = 1.0,
        interpupillaryPx = null,
        faceCenterX = null,
        faceCenterY = null,
        irisOffsetX = null,
        irisOffsetY = null,
        headYawDeg = null,
        headPitchDeg = null;

  /// Monotonic time of the frame.
  final int tMonoMs;

  /// Detector found a face.
  final bool facePresent;

  /// Detector confidence 0 to 1 (landmark quality when a face is present).
  final double confidence;

  /// Distance between pupil centres in camera pixels.
  final double? interpupillaryPx;

  /// Face centre in the frame, normalised 0 to 1.
  final double? faceCenterX;

  /// Face centre in the frame, normalised 0 to 1.
  final double? faceCenterY;

  /// Mean iris offset from the eye-socket centre, horizontal, as a fraction
  /// of eye width (-0.5 to 0.5). The main gaze feature.
  final double? irisOffsetX;

  /// Vertical iris offset as a fraction of eye height.
  final double? irisOffsetY;

  /// Head yaw in degrees (positive: turned to the camera's right).
  final double? headYawDeg;

  /// Head pitch in degrees (positive: looking up).
  final double? headPitchDeg;
}

/// Fixed numbers about the front camera, from the plugin once per session.
final class CameraIntrinsics {
  /// Creates intrinsics.
  const CameraIntrinsics(
      {required this.focalLengthPx,
      required this.frameWidthPx,
      required this.frameHeightPx});

  /// From the horizontal field of view in degrees and the frame width, when
  /// the platform reports no focal length.
  factory CameraIntrinsics.fromFieldOfView(
      {required double horizontalFovDeg,
      required int frameWidthPx,
      required int frameHeightPx}) {
    final half = horizontalFovDeg * 3.141592653589793 / 360.0;
    return CameraIntrinsics(
        focalLengthPx: (frameWidthPx / 2) / _tan(half),
        frameWidthPx: frameWidthPx,
        frameHeightPx: frameHeightPx);
  }

  /// Focal length in pixels of the frame the observations refer to.
  final double focalLengthPx;

  /// Frame width.
  final int frameWidthPx;

  /// Frame height.
  final int frameHeightPx;
}

double _tan(double x) {
  // Small, dependency-free tangent for the field-of-view conversion.
  var s = x, c = 1.0, term = x;
  for (var n = 1; n < 12; n++) {
    term *= -x * x / ((2 * n) * (2 * n + 1));
    s += term;
  }
  term = 1.0;
  for (var n = 1; n < 12; n++) {
    term *= -x * x / ((2 * n - 1) * (2 * n));
    c += term;
  }
  return s / c;
}

/// What the platform camera pipeline must offer.
abstract interface class FaceSource {
  /// Observations at the pipeline's rate (up to 30 Hz).
  Stream<FaceObservation> get observations;

  /// Camera numbers, available after [start].
  CameraIntrinsics get intrinsics;

  /// Opens the camera; the platform asks for permission the first time.
  Future<void> start();

  /// Closes the camera.
  Future<void> stop();
}
