# Gaze and Presence (`f4_gaze`)

Uses the front camera to detect presence, estimate viewing distance and track gaze, feeding attention into dose and driving the fixation blur stage.

Status: Dart logic built, tested and integrated with the Core kernel (see `docs/gates/F4.md`). The platform camera pipeline (face and landmark detector behind `FaceSource`), the butterfly animation and the Parent Settings readout arrive with the app shell.

| Field | Value |
|---|---|
| Extension points | dosePolicyHook, geometryProvider, stageHandle, capabilityProvider, eventPublish, uiFlow |
| Publishes | AttentionSample (a 1 Hz summary; never persisted) |
| Subscribes | none |
| Stages | fixationBlur |
| Provides | presence, gaze, distance |
| Requires | none |
| Network | False |
| Camera | True (numbers only cross into this package; no image is ever held) |
| Stores personal data | False (last gaze accuracy and a calibration count) |
| Child facing | False (the butterfly flow is a session step owned by the shell) |
| Storage schema | 1: key-value records `lastAccuracyDeg`, `sessionsCalibrated` |

## Modules

| File | What it does |
|---|---|
| `lib/f4_gaze.dart` | Entry point: manifest, capability and hook registration, `beginSession`, `calibrate`, `endSession`, streams for the three capabilities |
| `lib/src/camera.dart` | `FaceObservation` (the numbers a frame yields), `CameraIntrinsics`, the `FaceSource` interface the platform implements |
| `lib/src/distance.dart` | `DistanceEstimator`: pinhole model from pupil spacing and the age table of interpupillary distance; plausibility bounds |
| `lib/src/gaze.dart` | `GazeCalibration` (20-second butterfly, affine least squares, residual in degrees), `GazeModel`, `butterflyAt`, on-screen judgement |
| `lib/src/attention.dart` | `AttentionPolicy`: presence-only, gaze, degraded after 5 s of low confidence, restored after 1 s of good |
| `lib/src/blur_driver.dart` | `BlurDriver`: fixation blur sizes in degrees to pixels through `context.geometry`, enable and rate-limited update, stop when gaze is not trusted |

## How it fits

- **Distance first.** Every frame with pupil spacing becomes a `DistanceSample` on the geometry hook. The Core smooths it over two seconds, corrects pixels per degree live, ledgers `GeometryChanged` as the value drifts, nudges after 5 seconds out of range and pauses after 30.
- **Dose.** The full-rate attention stream goes to the dose hook; the Core folds it into each `SessionTick` (`attentive`, `facePresent`, `gazeOnScreen`, `distanceCm`). Looking away costs the dose; nothing else happens.
- **Blur.** With a trusted gaze model the fellow-eye blur follows the gaze at up to 30 Hz with the Core's own parameter shape; it is off whenever gaze is untrusted, off screen, or the face is gone.
- **Degradation.** Low confidence for 5 seconds drops to presence-only and disables the blur; the session never stops because the camera is poor.

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions in section 6: accuracy study on 20 children with ground-truth targets; camera pipeline under 15 percent of one CPU core; no measurable frame drops in playback; battery within budget.
