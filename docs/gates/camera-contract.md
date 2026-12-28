# Camera plugin contract: aligned with F4

Date: 28 December 2026. Outcome: **the plugin's Dart contract now carries exactly the numbers F4 consumes, plus the camera intrinsics; the app adapter is a one-to-one mapping; design 5.5 updated.**

## The problem

Phase 0 wrote the camera plugin interface before F4 existed, from design 5.5 as it then read: presence, a distance estimate in centimetres, and a gaze point. F4 was then built to the requirement that the feature, not the plugin, owns distance and gaze: its `FaceSource` takes the interpupillary pixel distance, the face centre, the iris offsets and head pose, and the camera intrinsics, and computes distance with its age table (gate report F4, "pinhole distance"). The two never met until the shell's adapter tried to map one onto the other.

## The fix

| Before (`FaceSample`) | After |
|---|---|
| `timestampMs` | `tMonoMs`, the platform monotonic clock the Core also reads |
| `facePresent`, `confidence` | unchanged |
| `distanceCm` | removed; F4 computes distance |
| `gazeX`, `gazeY` (screen point) | removed; replaced by `irisOffsetX`, `irisOffsetY` (fractions of eye size), `headYawDeg`, `headPitchDeg`; F4 maps them to the screen through its own calibration |
| none | `interpupillaryPx`, `faceCenterX`, `faceCenterY` |
| none | `CameraIntrinsics { focalLengthPx, frameWidthPx, frameHeightPx }`, on `BinoculaCamera.intrinsics` after `start()` |

`supportsGaze()` stays: a device without iris landmarks sends null iris offsets and F4 runs its presence-only fallback, which it already tests.

## Why the plugin, not F4

- **The plugin stays thin** (design 5.5, "F4 owns calibration and smoothing"). A distance estimate in the plugin would need the age table, the smoothing and the plausibility bounds F4 already has and tests; two implementations of one model would drift.
- **F4 is tested.** Its math suite covers the pinhole model and its inverse, the IPD table and the error budget. Changing F4 to take centimetres would discard that and move untested arithmetic into two native codebases.
- **Privacy is unchanged.** Every new field is relative or normalised: pixel distance between two points, a centre in `[0, 1]`, offsets in `[-0.5, 0.5]`, angles. None can rebuild an image; the threat model's camera item stays closed at the architecture level.

## What the native implementations must provide

- ML Kit Face Detection (both platforms): presence, confidence, face bounding box centre, head Euler angles Y and X.
- MediaPipe Face Landmarker (both platforms): pupil centres for `interpupillaryPx`, eye corners and iris for the offsets.
- ARKit on TrueDepth devices: the same fields from the face anchor where available.
- Intrinsics: the platform's focal length where reported, else derived from the horizontal field of view.
- Frame timestamps on the monotonic clock, in milliseconds.

## Verification

The plugin package depends on the Flutter SDK, which this build container lacks, so its Dart file is checked by the `flutter` CI job. The adapter in `app/binocula/lib/src/adapters.dart` is a field-for-field copy and will be analysed there too. F4's own suites (16 tests) are unchanged and green, as is everything else (`python3 tools/check_all.py`, analyzer, formatter, every package).
