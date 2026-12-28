# Brief: the camera plugin (iOS and Android)

Date: 28 December 2026. For: the engineers building `binocula_camera` on each platform. Scope: design section 5.5, plan workstream E (`docs/design/app-shell-plan.md`), the contract in `packages/binocula_camera/lib/binocula_camera.dart` and its history in `docs/gates/camera-contract.md`.

The plugin is small on purpose. It runs a face and landmark detector on the front camera and hands Dart about a dozen numbers per frame. Feature F4 (`packages/features/f4_gaze`) does everything with those numbers and is already built and tested: distance from the pinhole model, the butterfly gaze calibration, the attention policy, the blur. Your job is to make the numbers true, cheap and private.

## 1. What the plugin is, and is not

**Is:** camera session management, permission state, the detector, the conversion of its output into `FaceSample`, the camera intrinsics, and the privacy guarantees below.

**Is not:** distance estimation, gaze mapping, smoothing, calibration, thresholds, or anything shown on screen. The design's rule is "F4 owns calibration and smoothing in Dart". If a number needs a model to produce, it does not belong here. In particular do not estimate distance in centimetres and do not map gaze to the screen; the Phase 0 contract did both and was replaced (see `camera-contract.md`).

## 2. The privacy rule, which shapes the API

Design 5.8 and threat model T3: frames never leave the plugin, are never written, never retained past the detector call, never transmitted. The Dart API has no method that returns image data, and every field is relative or normalised so none can be used to rebuild an image. Keep it that way:

- No method, debug flag or log that emits pixels, landmark lists, or absolute landmark coordinates. Debug previews for your own development stay behind a compile-time flag that is off in every build that leaves your machine.
- No frame buffers held beyond the detector's call; no disk writes; no network.
- No third-party SDK with analytics. ML Kit and MediaPipe are allowed because they run on device; use their on-device models only, with any download-at-runtime model option turned off so the therapy works offline (design 9.2: offline 100 percent).
- The system camera indicator is the truth the parent sees; never suppress it. The app draws its own privacy indicator from `start` and `stop`.

## 3. The contract

| Member | What it does |
|---|---|
| `supportsGaze()` | True when the device can produce iris offsets: TrueDepth on Apple devices, or MediaPipe Face Landmarker available. Decides whether F4 runs gaze or presence-only. Answerable before `start`. |
| `start()` | Opens the front camera and the detector. Permission is already granted: F4 runs its own consent flow first and the app asks the OS. If permission is missing, throw; do not prompt from here. Resolves once `intrinsics` is known. |
| `stop()` | Stops everything and releases the camera. Called at the end of every block and on pause. |
| `intrinsics` | `CameraIntrinsics { focalLengthPx, frameWidthPx, frameHeightPx }` for the frames the samples describe. |
| `samples` | `Stream<FaceSample>` at up to 30 Hz while running. |

### 3.1 `FaceSample`, field by field

| Field | Definition | Source |
|---|---|---|
| `tMonoMs` | The frame's capture time on the platform monotonic clock, in milliseconds: `CACurrentMediaTime` based on the sample buffer's presentation time on iOS, `SystemClock.elapsedRealtime`-based frame timestamp on Android. F4 uses it for rate limiting and windows; the Core's own clock reads the same source. | capture |
| `facePresent` | Exactly one face detected with confidence at or above the detector's own threshold. Two faces: report `false` (F4 treats it as absent, which is the safe reading for dose). | detector |
| `confidence` | `[0, 1]`. With a face: landmark quality (tracking confidence, or for ML Kit a blend of its face probability and landmark availability). Without: `1.0` when the detector is sure the frame is empty. F4 degrades to presence-only after 5 seconds under 0.5, so a detector that reports 0.4 for a perfectly tracked face will switch gaze off; calibrate your mapping so a well-tracked face sits above 0.7. | detector |
| `interpupillaryPx` | Euclidean distance between the two pupil centres in pixels of the frame `intrinsics` describes. Iris centres from MediaPipe or ARKit where available; else the midpoint of each eye's inner and outer corners from ML Kit landmarks. F4's only input to distance, so this is the number that most needs to be right. | landmarks |
| `faceCenterX`, `faceCenterY` | Centre of the face bounding box, normalised to `[0, 1]`, origin top-left of the frame as the child sees the screen (see mirroring). | detector |
| `irisOffsetX`, `irisOffsetY` | Mean over both eyes of (iris centre minus eye-socket centre) divided by eye width (x) and eye height (y), in `[-0.5, 0.5]`. Positive x is toward the child's right in screen terms (see mirroring); positive y is up. Null when the device has no iris landmarks. The main gaze feature. | landmarks |
| `headYawDeg`, `headPitchDeg` | Head yaw positive when the child turns toward the camera's right (their left), pitch positive looking up. ML Kit Euler Y and X; ARKit face anchor transform; MediaPipe transformation matrix. F4 divides by 30 and fits affinely, so a consistent sign matters more than absolute accuracy. | detector |

When `facePresent` is false, send `FaceSample.noFace(tMonoMs)` and nothing else.

### 3.2 Mirroring

The front camera's frame is mirrored relative to what the child sees. Define everything in **screen terms**: `faceCenterX` grows as the child moves toward the right edge of the screen, `irisOffsetX` is positive when the child looks toward the right of the screen, yaw is positive when the head turns that way. Apply the mirror once, in the plugin, identically on both platforms, so F4's calibration is platform-independent. This is the single most likely cross-platform bug; the integration check in section 6 catches it.

### 3.3 Intrinsics

Focal length in pixels **of the processed frame**. If you downscale before the detector, scale the focal length by the same factor. Sources, in order of preference: iOS `AVCameraCalibrationData` or the sample buffer's intrinsic matrix attachment (`kCMSampleBufferAttachmentKey_CameraIntrinsicMatrix`, enable `isCameraIntrinsicMatrixDeliveryEnabled`); Android `LENS_INTRINSIC_CALIBRATION` with the active array size; otherwise derive from the horizontal field of view, `(width / 2) / tan(fov / 2)`, which F4 also knows how to do (`CameraIntrinsics.fromFieldOfView`). A 5 percent focal-length error is a 5 percent distance error; the Core tolerates 15 percent, so field-of-view derivation is acceptable, but prefer the platform's number.

## 4. Detectors

| Signal | iOS | Android |
|---|---|---|
| Presence, box, head pose | ARKit face tracking on TrueDepth devices; else Vision `VNDetectFaceLandmarksRequest` (landmarks give eye corners; pose from `roll`, `yaw`, `pitch`) or ML Kit Face Detection | ML Kit Face Detection (fast mode, landmarks on, classification off, tracking on) |
| Iris centres | ARKit `leftEyeTransform` and `rightEyeTransform` projected to the frame; else MediaPipe Face Landmarker (iris landmarks 468 to 477) | MediaPipe Face Landmarker |
| `supportsGaze` | TrueDepth present, or MediaPipe model bundled | MediaPipe model bundled |

Bundle the MediaPipe model in the app (a few megabytes; the download-size budget is 60 MB iOS and 40 MB Android for the whole app, so one model, not two). Where only ML Kit runs, send presence, box, pose and `interpupillaryPx` from the eye landmarks, with iris offsets null; F4's presence-only mode is tested and covers it.

Process at the camera's rate but publish at most 30 samples a second; drop frames rather than queue them, so latency stays under one frame. Downscale the frame to about 640 by 480 before detection; that is enough for a face at 30 to 60 cm and is where the CPU budget is met.

## 5. Budgets

From design 9.2 and the F4 gate:

| Metric | Target |
|---|---|
| CPU | under 15 percent of one core at 30 Hz on tier 1 (Pixel 6a, iPhone 12); on tier 2 drop to 15 Hz before exceeding it |
| Playback | no measurable frame drops in the engine while the camera runs; the camera pipeline runs on its own thread and queue, never on the UI or render threads |
| Battery | a 30-minute block under 18 percent with the camera (12 without), tier 1; 22 and 15 on tier 2 |
| Latency | capture to sample under 50 ms |
| Memory | steady; no growth across start and stop cycles |

F4 degrades gracefully when confidence drops, so under load prefer fewer good samples over many poor ones.

## 6. How it is verified

1. **Unit tests in the plugin** (native): the mirror convention, the intrinsics scaling with downscale, the `noFace` path, two faces reporting absent, the 30 Hz cap.
2. **Contract tests from Dart**: a Flutter integration test under `packages/binocula_camera/example` that starts the camera on a device pointed at a printed face target at a measured distance and checks, through F4's own `DistanceEstimator` with the target's known interpupillary spacing, that the estimate is within 10 percent at 30, 40 and 60 cm; that a target moved toward the screen's right increases `faceCenterX`; and that `intrinsics` is populated after `start`.
3. **F4's suites** are the oracle for semantics: `f4_gaze/test/math_test.dart` (pinhole model and inverse), `policy_test.dart` (confidence thresholds), `feature_test.dart` (presence-only fallback, session end stops the camera). If a field's meaning is unclear, those tests say what F4 expects.
4. **Budget measurements** on the six reference devices (design 9.1), recorded in the plugin's README for the F4 device gate.
5. **The accuracy study** (20 children with ground-truth targets) is F4's, not yours, but it needs this plugin on both platforms first.

## 7. Deliverables and order

1. **Presence and distance first** (design F4: "on phones, distance measurement is the first job"): `start`, `stop`, `intrinsics`, `facePresent`, `confidence`, `interpupillaryPx`, face centre, head pose, with iris offsets null and `supportsGaze` false. F4 runs presence-only against this and the shell's distance nudge works.
2. **Iris offsets** with MediaPipe on both platforms and ARKit where available; `supportsGaze` true. F4's butterfly calibration runs.
3. **Budgets measured** and the tier-2 rate adaptation.
4. **Hand-over**: README with measured numbers per device, the detector versions pinned, and a note of any field whose convention you had to interpret.

## 8. Definition of done

- Every field in section 3.1 is produced with the stated convention on both platforms, mirror applied in screen terms, verified by the contract tests on a device.
- `supportsGaze` is truthful per device; presence-only devices never send iris offsets.
- No pixel or absolute landmark ever reaches Dart, a log or a file; the system camera indicator is never suppressed; the plugin works with the device offline.
- CPU, latency, battery and memory within section 5 on tier 1, with the documented adaptation on tier 2.
- A full therapy block runs from the Dart shell with F4 enabled on a device: looking away costs the dose, leaning in moves the mask size, and the blur follows the butterfly-calibrated gaze.

## 9. Questions to settle early

- **Downscale resolution and rate on tier 2**: 640 by 480 at 15 Hz is the proposal; confirm against the CPU budget on the Galaxy A14.
- **ARKit versus MediaPipe on TrueDepth iPhones**: ARKit's face anchor is cheaper and more accurate but takes over the front camera session; confirm it coexists with nothing else the app needs from that camera (it does not today).
- **Two-faces policy**: reported as absent here. If the accuracy study finds parents often sit in frame, the alternative is "the largest face", decided with F4, not in the plugin alone.
