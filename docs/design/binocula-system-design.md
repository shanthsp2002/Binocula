# Binocula System Design

Version 0.6, 27 December 2026. Status: proposal for review. v0.2 moved to cross-platform phones and tablets; v0.3 added stored per-device display profiles; v0.4 records Phase 0 as complete and the Python CPU reference; v0.5 records the Dart Core as built and verified; v0.6 records F1 to F9 as built, and the Kit additions they brought (scheduler, capability lookup, event envelope, prescription summary, sensor streams and context geometry, ledger export, secrets and signed prescriptions, the optics formula and acuity summaries, content items and sources, display-mode encoders).

Target devices: **Android phones and tablets, iPhone, iPad.**

Companion document: `docs/amblyopia-app-requirements-research.md` (the evidence base). Requirement IDs from that document (C1 to C9, D1 to D8, A1 to A8, S1 to S7, R1 to R8) are referenced throughout as traceability anchors.

---

## 0. One-page summary

Binocula is a home dichoptic (two-eye) therapy app for children aged 4 to 12 with amblyopia. It plays children's video so that the weak eye sees the picture at full contrast and the strong eye sees a reduced-contrast, partly masked version. The brain must use both eyes to see the whole picture. Every second of viewing is logged on the device as the only record of dose. A clinician prescribes and supervises; a parent runs the sessions.

The system is a **small, stable Core plus plug-in features**. The Core owns the therapy engine, the dichoptic render engine, the dose ledger, storage, security and the plug-in contract. Everything else (gaze tracking, rewards, reminders, clinician portal, home acuity check, content library, headset modes, games) is a feature package that registers into the Core through a fixed, versioned contract and can be added, replaced or removed without touching Core code.

Delivery is strictly sequential: Core first, built and tested to its exit gate; then one feature at a time, each built, tested and fixed to its own gate before the next starts.

**Platform decision (D1):** one Flutter application with the Core domain written once in Dart, plus two thin native **Dichoptic Engines** (Swift and Metal for iPhone and iPad; Kotlin and OpenGL ES 3 for Android) behind a single Dart interface. The engines are deliberately small (decode, shader chain, present) and are proven equivalent by golden-image tests against a CPU reference. Section 3 gives the reasoning and the alternatives.

Quality targets: 60 frames per second at p95 on tier-1 devices and a locked 30 fps on tier-2 Android devices, cold start under 2 seconds, download under 40 MB on Android and 60 MB on iOS without content, at most one second of logged dose lost on crash or power loss, no third-party tracking SDKs, all child data encrypted at rest, no personal data leaves the device without a feature the parent explicitly enables.

---

## 1. Goals, principles and non-goals

### 1.1 Product goals

| Goal | Measure |
|---|---|
| Deliver the prescribed dichoptic dose at home on the family's existing device | Logged attentive minutes per week vs prescription (A1, A2) |
| Be something a 4 to 7 year old asks to do again | Block completion rate, usability rounds with children |
| Give clinicians trustworthy data | 100 percent of dose from device logs; tamper-evident ledger (A1) |
| Be safe under supervision | Safety pauses, adverse-event capture, fellow-eye tracking (S1 to S3, S7) |
| Be approvable later | IEC 62304-style traceability from requirement to test from day one (R1, R2) |

### 1.2 Engineering principles

1. **Core is small and boring.** It changes rarely and only through versioned contracts. If a change does not belong to playback, dose, storage, security or the plug-in contract, it is a feature.
2. **Features are leaves.** A feature depends on the Core SDK only. Features never import each other. They talk through typed events and declared capabilities.
3. **Write the domain once.** Ledger, contrast ramp, session engine, kernel and all screens are Dart and run identically on every platform. Only what must touch the GPU or the camera is native, and that native code is specified and golden-tested so two implementations behave as one.
4. **Fast by budget, not by hope.** Every module has a numeric performance budget per device tier (section 9) enforced by automated tests on real devices.
5. **Local-first.** Fully functional offline. Network is a feature.
6. **Privacy by construction.** The Core stores no name, no face, no camera frame. Age is birth month and year only. Anything beyond that is a feature with its own consent flow.
7. **Fun is a feature, not a coat of paint.** The Core ships a calm, friendly, no-reading session shell. Rewards, characters and stories are plug-ins so they can be measured against logged adherence and swapped if they do not help (A6).
8. **Done means tested on a child's device.** Gates require real-device runs on the oldest supported phone of each platform, not simulators.
9. **Therapy in degrees, not pixels.** Mask shapes, blur radius and minimum screen size are specified in degrees of visual angle and converted per device from physical screen size and viewing distance. This is what makes a 6-inch phone and a 13-inch tablet deliver the same therapy.

### 1.3 Non-goals for version 1

- Diagnosis or screening of amblyopia. Binocula treats a diagnosed condition under prescription (C1).
- Replacing clinic acuity testing (C9 is monitoring only).
- Teenagers as a target group (A8).
- Any efficacy claim before a clinical study (S4, R5).
- Watches, TVs, desktop.

---

## 2. Scope and delivery phases

| Phase | Deliverable | Depends on | Exit gate |
|---|---|---|---|
| 0 | Specifications: schemas, render reference and golden images, ramp test vectors, Kit v1.0 contract, device tier list | none | Reviewed and frozen |
| 1 | **Core**: Dart domain (kernel, therapy engine, ledger, store, security, scheduler), two native Dichoptic Engines (anaglyph), session shell, parent gate, local content import | 0 | Core gate (section 11.4) on 6 reference devices |
| 2 | F1 Display and Distance Calibration (anaglyph crosstalk, brightness, screen geometry, viewing distance) | 1 | Feature gate |
| 3 | F2 Parent Home (dashboard, schedule, reminders, adverse-event report) | 1 | Feature gate |
| 4 | F3 Fun Layer (companion, stickers, episode framing) | 1 | Feature gate plus adherence A/B readout |
| 5 | F4 Attention and Gaze (presence, distance, gaze estimate, fixation blur, attentive-minute counting) | 1, F1 | Feature gate plus accuracy study |
| 6 | F5 Clinician Portal and Sync | 1, F2 | Feature gate plus security review |
| 7 | F6 Home Acuity Check | 1, F2 | Feature gate plus agreement study |
| 8 | F7 Content Library | 1 | Feature gate |
| 9 | F8 Stereo Viewer Modes (phone-in-cardboard split screen; standalone headsets later) | 1, F1 | Feature gate |
| 10 | F9 Binocular Games (ages 7 plus) | 1, F3, F4 | Feature gate plus separate efficacy plan (D6) |

Phase 1 alone is a usable therapy tool for a supervised pilot on any supported phone or tablet: a parent imports a cartoon, the child watches it dichoptically through red/blue glasses, dose is logged.

---

## 3. Platform decision

### 3.1 Constraints

- Android and iOS phones and tablets from one team.
- Per-frame GPU processing of video at the display refresh rate: contrast scaling, procedural masks, optional blur at a gaze point, anaglyph or split-screen encoding.
- Front-camera presence, distance and gaze tracking at 30 fps alongside playback, on-device only.
- Zero tolerance for stutter from a 4 year old.
- Children's app rules on both stores: Apple Kids Category and Google Play Families policy forbid third-party advertising and most analytics SDKs and require an adult gate (R3).
- Lightweight download and fast start on mid-range Android phones.

### 3.2 Options

| Option | Render pipeline | Camera and gaze | Kid UI and later games | Size and start | Verdict |
|---|---|---|---|---|---|
| **Flutter shell plus thin native engines** | Native: Metal on Apple, OpenGL ES 3 on Android, each about 2 to 3 thousand lines, exposed as a texture to Flutter | ML Kit face detection (both platforms) for presence and distance; MediaPipe Face Landmarker (both) for iris landmarks; ARKit upgrade path on iOS | Flutter animations, Rive or Lottie for the companion; Flame for games later | Small (Flutter runtime about 10 MB), start under 2 s | **Recommended** |
| Unity | One C# pipeline: VideoPlayer to RenderTexture plus shaders | AR Foundation face tracking on both | Excellent for games and headsets | 30 to 50 MB plus runtime, 3 to 5 s start, weak forms and accessibility | Alternative if games and headsets move to Phase 2 |
| React Native with Skia | Skia video frames can be shaded in one codebase, but per-frame image upload at 60 fps is unproven on mid-range Android | Native modules per platform | Fine | Medium | Rejected on render-path risk |
| Kotlin Multiplatform plus Compose Multiplatform | Native engines per platform anyway; shared Kotlin domain | Native per platform | Compose Multiplatform on iOS is young | Medium | Rejected for now; revisit if the team is Kotlin-first |
| Two fully native apps | Best raw performance | Best | Twice the UI work forever | Smallest | Rejected: doubles every screen and every test |

Why Flutter cannot do the shader itself: Flutter's fragment shaders cannot sample a platform video texture; the `Texture` widget composites an externally rendered surface. So the processing belongs in a native engine that owns the decoder and hands Flutter a finished frame. This is the same pattern Flutter's own video player uses, with our shader chain inserted before presentation.

### 3.3 Decision

**D1. One Flutter app, Dart Core, two thin native Dichoptic Engines behind one Dart interface.** Flutter 3.x stable with Impeller, Dart 3, pub workspaces for the monorepo. Minimum targets: iOS 16 (iPhone 8 Plus and later for therapy, iPad 6th generation and later); Android 10 (API 29) with OpenGL ES 3.0, 3 GB RAM, 64-bit. Minimum physical screen 5.5 inches diagonal for therapy, so the iPhone 8, iPhone SE and iPhone 13 mini run the parent and clinician screens but not therapy mode.

**D2. Every contract is platform-neutral.** JSON Schema for every persisted or exchanged type; the render algorithm as a documented CPU reference with golden images that both engines must match; the contrast ramp as a pure function with test vectors. The two engines are two implementations of one spec, not two designs.

**D3. GPU stages are an engine concern with a versioned stage catalogue.** Features cannot ship their own shaders (a Dart package cannot inject GPU code). Instead the engines ship a catalogue of optional stages (today: `fixationBlur`, `vignette`, `colorMatrix`) that features enable and parameterise through the Kit. Adding a new stage is a Core release with golden tests on both engines; wiring it to behaviour is a feature. This keeps features decoupled while keeping GPU code specified and tested in one place.

**D4. Viewing geometry is stored data, not runtime guesswork.** Every therapy parameter is specified in degrees of visual angle in `Specs/devices/therapy_geometry.json`, and every known device has a generated profile in `Specs/devices/display_profiles.json` holding its physical size, pixels per centimetre, default and allowed viewing distances, pixels per degree, and the resulting mask and blur sizes in pixels (defaults: 35 cm phone, 45 cm small tablet, 50 cm tablet; measured live by F4 when present). The profiles are produced by `tools/devices/generate_profiles.py` from `devices.csv`, and CI fails if the output is stale. Unknown devices get a computed profile that F1 must confirm. A device whose profile says `therapyAllowed = false` (under 5.5 inches, or no distance satisfies the field and feature-size limits) refuses therapy mode and says why. See `Specs/devices/README.md` for the formulas and a worked example.

---

## 4. Architecture overview

### 4.1 Layers

```
+----------------------------------------------------------------------------+
|  Features (Dart leaf packages)                                              |
|  F1 Calibration  F2 Parent Home  F3 Fun  F4 Gaze  F5 Clinician  F6 ...      |
+----------------------------------------------------------------------------+
|  binocula_kit (Dart plug-in SDK: Feature, slots, events, capabilities,       |
|  stage catalogue handles)                                                   |
+----------------------------------------------------------------------------+
|  binocula_core (Dart): Kernel | Therapy Engine | Dose Ledger | Store |       |
|  Security | Scheduler | Geometry | Session Shell | Parent Gate               |
+----------------------------------------------------------------------------+
|  binocula_engine (Dart interface + federated plugin)                         |
|    engine_ios (Swift, Metal, AVFoundation)   engine_android (Kotlin, GLES3,  |
|    Media3 ExoPlayer)                                                        |
|  binocula_camera (Dart interface + federated plugin)                        |
|    ML Kit face detection, MediaPipe Face Landmarker; ARKit on iOS optional  |
+----------------------------------------------------------------------------+
|  Flutter runtime, platform SDKs                                             |
+----------------------------------------------------------------------------+
```

Dependency rules enforced by package boundaries and a CI lint:

- Features import `binocula_kit` only.
- `binocula_core` imports `binocula_engine` and `binocula_camera` interfaces, never a platform implementation and never a feature.
- `binocula_kit` re-exports only what features need; it is versioned semantically and features declare the range they support.
- Native code lives only under `engine_ios`, `engine_android` and the camera plugin. Nothing else may add a platform channel.

### 4.2 How a feature plugs in

A feature is a Dart package exposing one class implementing `Feature`:

```dart
abstract class Feature {
  FeatureManifest get manifest;             // id, version, kit range, capabilities needed and provided, declaresNetwork
  Future<void> migrate(SchemaVersion? from, FeatureStore store);
  void register(FeatureRegistry registry, FeatureContext context);
}
```

Extension points offered by the registry. If a feature needs something not listed, the Kit gains a new versioned extension point; a feature never reaches around it.

| Extension point | What a feature can do | Example |
|---|---|---|
| **UI slots** | Add a card to Home, a section to Parent Settings, an overlay to the in-session screen, a full-screen flow | F2 dashboard card; F3 sticker overlay |
| **Event subscriptions** | Receive typed events (session started, tick, paused, ended, contrast changed, app lifecycle) | F4 listens to ticks |
| **Event publication** | Publish Kit-declared events | F4 publishes `AttentionSample` |
| **Stage handles** | Enable and parameterise catalogue GPU stages within declared budgets | F4 enables `fixationBlur` and streams the gaze point |
| **Dose policy hooks** | Provide the signal the ledger uses to classify a second as attentive | F4 provides presence and gaze-on-screen |
| **Geometry providers** | Provide live viewing distance | F4 provides camera-measured distance; Core falls back to defaults |
| **Content providers** | Supply playable items through a uniform interface | F7 licensed library |
| **Display modes** | Choose an engine encoder (anaglyph in Core; split-screen stereo for cardboard in F8) | F8 |
| **Schedulers** | Register background tasks and notifications through the Core scheduler (quiet hours and caps enforced) | F2 reminders |
| **Capabilities** | Declare provided capabilities others may query | F5 provides `Prescription`; Core falls back to a local one |
| **Data export** | Contribute to the encrypted export bundle | F5 ships ledger segments |

Features never get raw camera frames, write access to the ledger, another feature's storage namespace, or network unless the manifest declares it and the parent consented in that feature's own flow.

### 4.3 Isolation and failure

- Every feature sits behind a flag in Core settings, default off until its gate passes. Kill-switch tested.
- A feature that throws in `migrate` or `register` is disabled for that launch and logged; a therapy session never fails because a plug-in failed.
- Catalogue stages carry GPU budgets. A stage over budget for 60 consecutive frames is dropped, a `StageDropped` event is logged, and the Core pipeline continues (F4 blur degrades to Core masks).
- Each feature's handlers run on their own Dart isolate or serial queue with a watchdog: over 50 ms logged, over 500 ms cancelled.
- The native engines run on their own threads; a Dart stall cannot stall video, and an engine fault surfaces as an error event the Core turns into a clean pause with the block closed in the ledger.

---

## 5. Core modules

### 5.1 Kernel (Dart)

App lifecycle, feature discovery (a compile-time list in the app target), flag evaluation, `FeatureContext` injection, the typed event bus (synchronous publish, asynchronous per-subscriber delivery, `Codable` payloads), the capability registry with Core defaults, the UI slot registry, crash recovery (resume an open session found in the ledger).

### 5.2 Therapy Engine (Dart)

Turns a prescription and contrast state into a session plan, drives the native engine, emits ticks.

**Prescription** (C5; Core type; from F5 or entered locally behind the parent gate):

```json
{
  "dailyMinutes": 60,
  "daysPerWeek": 6,
  "courseWeeks": 12,
  "minBlockMinutes": 15,
  "maxBlockMinutes": 30,
  "contrastPolicy": { "type": "ramp", "startPercent": 20, "stepUpPercent": 5, "stepDownPercent": 5, "qualifyingMinutes": 15, "maxPercent": 100 },
  "maskPolicy": { "coverageFraction": 0.25, "rotationSeconds": 30, "featureSizeDeg": 3.0, "styles": ["blobs", "bars", "patches"] },
  "geometry": { "minScreenInches": 5.5, "targetDistanceCm": { "phone": 40, "tablet": 50 } },
  "clinicianLocked": false,
  "startDate": "2027-01-10",
  "followUps": ["2027-02-07", "2027-04-04"]
}
```

**Contrast ramp** (D3). Pure function `nextContrast(state, yesterdaySummary, policy)` evaluated once per calendar day at first session start. Defaults mirror the PEDIG Dig Rush rule adapted to passive video: fellow-eye contrast changes only if the previous day reached `qualifyingMinutes` of attentive viewing; up by `stepUpPercent` on a qualifying day with no difficulty report; down by `stepDownPercent` after a parent-reported difficulty or clinician instruction; clamped. A `fixed` policy is supported because Luminopia appears to hold a constant level. Which is clinically better is open; it is a clinician setting.

**Session plan.** One block between `minBlockMinutes` and `maxBlockMinutes` (A3), proposed from remaining daily minutes, confirmed by the parent. The child sees a progress ring, never minutes.

**States:** `idle -> preparing -> playing <-> paused -> ending -> ended`, plus `interrupted` (background, call, low power, safety pause). Every transition is an event with monotonic and wall clocks.

**Ticks.** Once per second in `playing`: `SessionTick { sessionId, seq, monotonicMs, contrastPercent, maskSeed, playbackPositionMs, attentive: bool?, distanceCm: double? }`. `attentive` is null without F4 and treated as attentive.

### 5.3 Geometry (Dart)

Loads the device's profile from `Specs/devices/display_profiles.json` (bundled with the app) by model identifier, or computes one for an unknown device from platform-reported pixels per centimetre pending F1 confirmation. Converts degrees to pixels with `pxPerDeg = pixelsPerCm * 2 * distanceCm * tan(0.5 deg)`. Viewing distance is the profile default or the live F4 value, smoothed over 2 seconds. Publishes `GeometryChanged` so the engine updates mask feature size and blur radius. Refuses therapy when the profile says so, and pauses (counting nothing) when the live distance stays outside the allowed range for 30 seconds. The constants and formulas are documented in `Specs/devices/README.md`; the Dart implementation must reproduce the generator's numbers for every profile in a unit test.

### 5.4 Dichoptic Engine (native, one spec, two implementations)

**Dart interface** (`binocula_engine`):

```dart
abstract interface class DichopticEngine {
  Future<int> createTexture({required int widthPx, required int heightPx}); // Flutter Texture widget target
  Future<void> load(ContentSource source);                     // local file, HLS url (DRM later)
  Future<void> play(); pause(); seek(Duration);
  Future<int> uploadMask(List<int> rg8Bytes, {required int widthPx, required int heightPx});
  void setParams(Map<String, Object?> paramsJson);            // the whole engine_params set, stages included
  Stream<EngineEvent> get events;                              // frame stats, stage dropped, failures, ended
  Future<void> dispose();
}

abstract interface class DichopticEngineTestHooks {           // goldens only; compiled out of release
  Future<void> loadStill(List<int> pngBytes);
  Future<CapturedFrame> debugCaptureFrame();
}
```

The interface as built is `packages/binocula_engine/lib/binocula_engine.dart`; stages are part of the parameter set rather than a separate call, folded in by the shell's render driver. The Dart half of the golden harness is `golden_harness.dart` in the same package.

**Pipeline (identical on both platforms):**

1. **Acquire** a decoded frame as a GPU texture with zero copy: Apple `AVPlayerItemVideoOutput` and `CVMetalTextureCache`; Android Media3 ExoPlayer to a `SurfaceTexture` bound as an external OES texture.
2. **Fellow-eye contrast:** `mix(meanGray, src, contrast)` with a running mean luminance so dimming contrast does not darken. Amblyopic eye gets `src`.
3. **Mask:** a procedural, seeded mask `M` in `[0,1]` with soft-edged shapes of `featureSizeDeg` converted to pixels, covering `coverageFraction`. Amblyopic eye shows `src` where `M < 0.5` and neutral grey elsewhere; fellow eye shows the complement. Seed rotates every `rotationSeconds` with a half-second cross-fade (D1, D2, D4).
4. **Catalogue stages** at slot `post-mask`: `fixationBlur` (Gaussian of radius in degrees centred at a normalised gaze point, fellow eye only), `vignette`, `colorMatrix`.
5. **Encode:** `anaglyph` (Core): one eye to red, the other to green and blue, chosen by amblyopic eye, multiplied by F1's 3x3 crosstalk-compensation matrix (identity by default) (D7). `splitStereo` (F8): side-by-side with lens distortion parameters for cardboard viewers.
6. **Present** to the Flutter texture at the display refresh rate, triple-buffered. On tier-2 Android devices the engine locks to 30 fps to avoid judder rather than drop frames unpredictably.

**Reference and goldens.** `Specs/render/` holds the algorithm, a CPU reference in Python with NumPy (exact, slow, used only at build time to generate fixtures) and 24 golden cases. The Dart Core reproduces the mask generator bit-exactly against the golden masks (ADR 0004). Both engines must match within 2 of 255 per channel on all pairs on device, 4 of 255 on emulators. This is what makes two engines behave as one and lets a reviewer trust either.

**Engine size discipline.** Each engine is capped at roughly 3,000 lines excluding shaders and tests. Anything that is not decode, shader chain, present or stats belongs in Dart.

### 5.5 Camera plugin (native, thin)

Exposes to Dart at most a dozen numbers per frame, exactly what F4's `FaceSource` consumes: face present with confidence, interpupillary pixel distance, face centre (normalised), iris offsets as fractions of eye size, head yaw and pitch, frame timing, and once per run the camera intrinsics (focal length in pixels, frame size). Never a pixel, and nothing from which one could be rebuilt. Distance is not estimated in the plugin: F4 computes it from the interpupillary pixel distance, the intrinsics and its age table, and owns calibration and smoothing in Dart. Implementation: ML Kit Face Detection for presence on both platforms; MediaPipe Face Landmarker for iris on both; ARKit on TrueDepth iPhones and iPads when available. The contract is `packages/binocula_camera/lib/binocula_camera.dart`; the app maps it one to one in `app/binocula/lib/src/adapters.dart`.

### 5.6 Dose Ledger (Dart, SQLite)

- Append-only `ledger_events(seq, session_id, ts_wall, ts_mono, type, payload, prev_hash, hash)` with `hash = SHA-256(prev_hash || seq || ts_mono || type || payload)`; chain head mirrored to secure storage so deletion is detectable.
- Batched one-second writes in a transaction with `synchronous=FULL`; at most one second lost on crash or power loss, verified by the kill test.
- Derived daily summaries recomputed from events; features never write them.
- `attentive_seconds` counts ticks where `attentive != false` in `playing`; elapsed and paused seconds kept separately (A2).
- Retention: course plus 12 months (C7), then compaction to summaries unless synced by F5.

### 5.7 Store (Dart)

SQLite through `sqflite` (or `drift` if type safety proves worth the size) in WAL mode. Encryption: SQLCipher build on both platforms with the key in platform secure storage (Keychain, Android Keystore), because iOS Data Protection has no Android equivalent and the Core must behave identically. Namespaced tables (`core_*`, `f_<id>_*`) with per-namespace versioned migrations.

### 5.8 Security (Dart plus platform secure storage)

- **Parent gate:** 4 to 6 digit PIN with biometrics as convenience; lockout after 5 failures for 5 minutes; required for settings, prescription, exports and any feature that leaves the device. Satisfies Apple Kids Category and Google Play Families adult-gate expectations (R3).
- **Keys:** per-install symmetric key in Keychain or Keystore (hardware-backed where available) for the database and the ledger chain seed. Nothing derived from the PIN alone.
- **Data minimisation:** profile is `nickname`, `avatar`, `birthMonth`, `birthYear`, `amblyopicEye`. Identity lives with the clinician; pairing uses an opaque code (R3, R4).
- **Camera:** frames never leave the native plugin; Dart receives numbers only. Enforced by the plugin's API shape and reviewed at F4's gate.
- **No third-party analytics, ads or crash SDKs** in the app. Platform crash reporting only. Local diagnostic log exportable by the parent.
- **Transport:** TLS 1.3 with certificate pinning in F5 only; the Core has no network code; a CI lint fails any Core or feature import of `dart:io` sockets or `http` without `declaresNetwork` in the manifest.
- **Threat model** in `docs/design/threat-model.md`, updated at every gate.

### 5.9 Scheduler (Dart plus platform plugins)

Wraps `flutter_local_notifications` and `workmanager`. Features request templates and slots; the Core enforces quiet hours and a daily cap.

### 5.10 Session Shell (Flutter, Core)

- **Start:** big Play character, avatar, today's ring. No required reading; icons plus spoken prompts.
- **Pre-flight (parent):** glasses on, red/blue glasses on, distance illustration showing this device's default distance from its profile, brightness set to the profile's target fraction, rotate to landscape. One tap each.
- **In session:** full-screen texture, thin progress ring, large pause button, nothing else. Volume and brightness held in a calibrated band. Notifications suppressed (Do Not Disturb hint on Android, Focus hint on iOS).
- **Phone specifics:** landscape locked; system gestures edge-protected; incoming call pauses and closes the block cleanly; a `distance` nudge (gentle icon) when F4 reports the child closer than target.
- **End:** cheerful finish, back to the parent. F3 extends with stickers and streaks.
- **Interruptions:** background or lock pauses and closes the block; return within 10 minutes resumes, otherwise the remainder is offered as a new block.

Rules: touch targets at least 64 logical pixels, animations under 300 ms, no dark patterns, no rushing countdowns, pause always available (R3).

### 5.11 Content provider (Core) and local content

`ContentItem { id, title, durationMs, ageBand, source }` and `ContentSource` for local files imported through the system file picker (both platforms), so Phase 1 works without a library. Playback always goes through the native engine's player (AVPlayer, ExoPlayer) so DRM-protected HLS and DASH can be added by F7 without touching the shader chain.

---

## 6. Feature packages

Each feature inherits the generic gate (11.5) and lists its own additions.

### F1 Display and Distance Calibration
- **Anchors:** D1, D7, D4 geometry.
- **Extension points:** Parent Settings slot; provides `CalibrationMatrix` and confirms screen geometry.
- **Method:** parent looks through each filter at pure-channel test patches and taps which patches are invisible; derive a 3x3 crosstalk-compensation matrix and brightness ceiling, stored per device plus glasses model. Confirms physical screen size (credit-card overlay check) to correct unreliable Android density reports. Sets the viewing-distance target illustration.
- **Gate additions:** crosstalk under 5 percent on 3 reference glasses across the 6 reference devices.
- **Status:** Dart logic built and tested; see `docs/gates/F1.md`.

### F2 Parent Home
- **Anchors:** A4, A5, S2, C6.
- **Behaviour:** weekly attentive minutes vs target; next follow-up; one-tap report of double vision, new eye turn or headache raising a `SafetyPause` honoured until cleared by parent or clinician; reminders within Core caps.
- **Gate additions:** every dashboard figure reproduced from ledger events by an independent test.
- **Status:** Dart logic built and tested; see `docs/gates/F2.md`.

### F3 Fun Layer
- **Anchors:** A6, principle 7.
- **Behaviour:** in-session companion reacting at milestones; end-of-block sticker and streak; sticker book on Home. Rewards for showing up and finishing, never for exceeding the prescription; no loss-aversion; no purchases.
- **Gate additions:** flag A/B against logged adherence in at least 40 families for 4 weeks before default-on.
- **Status:** Dart logic built and tested; see `docs/gates/F3.md`.

### F4 Attention and Gaze
- **Anchors:** A2, D5, D4 geometry.
- **Extension points:** dose hook, geometry provider, `fixationBlur` stage handle, `AttentionSample` event.
- **Method:** camera plugin numbers only; 20-second follow-the-butterfly calibration per session; expected accuracy 2 to 4 degrees, enough for a central blur of about 5 degrees. On phones, distance measurement is the first job: it corrects pxPerDeg live and nudges the child back to target distance.
- **Degradation:** low confidence for 5 seconds disables the blur stage and falls back to presence-only attentiveness.
- **Gate additions:** accuracy study on 20 children with ground-truth targets; camera pipeline under 15 percent of one CPU core; no measurable frame drops in playback; battery within budget.
- **Status:** Dart logic built and tested; see `docs/gates/F4.md`.

### F5 Clinician Portal and Sync
- **Anchors:** C1, C5, C6, S1, S3, S7, R4.
- **Design:** separate web app and API; one-time pairing code; signed ledger segments pushed, chain verified server-side; signed prescriptions and follow-ups pulled; parent consent captured and revocable.
- **Gate additions:** external security review; threat model update; audit log.
- **Status:** Dart logic built and tested; see `docs/gates/F5.md`.

### F6 Home Acuity Check
- **Anchors:** C9, S1. Matched-distance symbol test with parent as proctor, clearly labelled monitoring only; 2-line drop flags F2 and F5. Uses Geometry for letter sizing on any screen.
- **Gate additions:** agreement study against clinic acuity.
- **Status:** Dart logic built and tested; see `docs/gates/F6.md`.

### F7 Content Library
- **Anchors:** D2, D8. Licensed catalogue, downloads, parental controls; DRM via FairPlay and Widevine through the engines' players.
- **Status:** Dart logic built and tested; see `docs/gates/F7.md`.

### F8 Stereo Viewer Modes
- **Anchors:** D1, S6.
- **Phone-in-cardboard** first: `splitStereo` encoder with lens parameters for common viewers, IPD gate, no coloured glasses needed, a low-cost route to true per-eye separation. Standalone headsets (Quest, Pico, visionOS) later as separate targets sharing Specs; this is where the Unity alternative would be revisited.
- **Status:** Dart logic built and tested; see `docs/gates/F8.md`.

### F9 Binocular Games
- **Anchors:** D6. Flame-based, unwinnable monocularly by construction; same contrast ramp; separate efficacy plan.
- **Status:** Dart logic built and tested; see `docs/gates/F9.md`.

---

## 7. Data model (Core)

```
child_profile(id, nickname, avatar, birth_month, birth_year, amblyopic_eye, created_at)
device_geometry(device_id, px_per_cm_x, px_per_cm_y, screen_inches, confirmed_by_user, updated_at)
prescription(id, child_id, json, source {local|clinician}, signed_by, valid_from, valid_to)
contrast_state(child_id, date, fellow_contrast_percent, reason)
session(id, child_id, started_at, ended_at, planned_minutes, display_mode, content_id, device_id, end_reason)
ledger_events(seq, session_id, ts_wall, ts_mono, type, payload, prev_hash, hash)
daily_summary(child_id, date, attentive_seconds, elapsed_seconds, paused_seconds, blocks, contrast_min, contrast_max, computed_at)
safety_pause(id, child_id, raised_by, reason, raised_at, cleared_by, cleared_at)
settings(namespace, key, value)
feature_state(feature_id, enabled, version, last_error)
```

Kit v1 events: `SessionStarted`, `SessionTick`, `SessionPaused`, `SessionResumed`, `SessionEnded`, `ContrastChanged`, `MaskRotated`, `GeometryChanged`, `StageDropped`, `EngineError`, `SafetyPauseRaised`, `SafetyPauseCleared`, `AdverseEventReported`, `AttentionSample`, `CalibrationUpdated`, `PrescriptionUpdated`, `AppForegrounded`, `AppBackgrounded`.

Schemas in `Specs/schemas/*.json`, validated on encode and decode in tests.

---

## 8. Kid-facing experience principles

1. One thing on screen: start, watch, done. Everything else is behind the parent gate.
2. No reading required: icons plus short spoken prompts in the family's language.
3. Short blocks by default: 15 to 25 minutes for ages 4 to 6, up to 30 for older children (A3).
4. The child controls pause, always, with no penalty.
5. Companion, not coach: happy to see the child, celebrates finishing, never nags.
6. Their shows: content choice is the biggest lever, so the picker comes right after Play.
7. Calm visuals: no flashing, brightness within the calibrated band, Reduce Motion honoured.
8. Fair to attention: looking away stops the count, nothing bad happens on screen.
9. Phone-friendly: landscape, propped up at arm's length; the app shows a propping illustration and nudges on distance rather than scolding.

---

## 9. Device tiers and budgets

### 9.1 Reference devices (the gate matrix)

| Tier | Devices | Expectation |
|---|---|---|
| 1 | iPhone 12, iPad (9th gen), Pixel 6a, Samsung Galaxy Tab S6 Lite (2022) | 60 fps, all stages |
| 2 | iPhone 8 Plus, Samsung Galaxy A14 (4 GB), Redmi Note 10 | locked 30 fps, F4 blur may be dropped automatically |
| Reject | below Android 10, below 3 GB RAM, no GLES 3.0, screen under 5.5 inches | therapy mode disabled with explanation; parent screens still work |

### 9.2 Budgets

| Metric | Tier 1 | Tier 2 | Measured by |
|---|---|---|---|
| Frame time p95 during playback | under 16.7 ms, zero hitches over 100 ms in 30 min | under 33 ms at locked 30 fps | integration test on device, field metrics via platform tools |
| Engine GPU time per frame (Core pipeline) | under 6 ms | under 12 ms | Metal counters; GL timer queries |
| `fixationBlur` stage | under 2 ms | dropped if over 4 ms | same |
| Cold start to Home | under 2.0 s | under 3.0 s | launch metric |
| Tap to video playing (local) | under 1.5 s | under 2.5 s | instrumented |
| Memory during playback | under 250 MB, growth under 10 MB in 30 min | under 200 MB | leak test |
| Download size without content | iOS under 60 MB, Android under 40 MB (app bundle split by ABI) | same | store reports |
| Battery, 30-minute block | under 12 percent without F4, under 18 percent with F4 | under 15 and 22 percent | device test |
| Ledger durability | at most 1 s lost on kill or power loss | same | kill harness |
| Crash-free sessions | 99.8 percent | same | platform crash reports |
| Offline | 100 percent of therapy | same | airplane-mode suite |

Rules that protect budgets: no feature work on the UI thread during playback; features on their own isolates or queues with watchdogs; engines on their own threads; stages dropped before frame rate.

---

## 10. Repository layout (pub workspace monorepo)

```
Binocula/
  docs/                      research, design, threat model, risk register, ADRs, gate reports
  Specs/
    schemas/                 JSON Schema for every persisted or exchanged type
    render/                  algorithm spec, Python CPU reference, golden images
    contrast/                ramp spec and test vectors
    kit/                     Kit contract versions and change log
    devices/                 therapy_geometry.json, devices.csv, generated display_profiles.json, schema, README
  packages/
    binocula_core/           kernel, therapy engine, geometry, ledger, store, security, scheduler, session shell
    binocula_kit/            plug-in SDK
    binocula_shell/          Flutter-free composition root: bootstrap, feature list, day planning, session coordination
    binocula_engine/         Dart interface, platform interface, golden test harness
      engine_ios/            Swift, Metal, AVFoundation
      engine_android/        Kotlin, GLES3, Media3 ExoPlayer
    binocula_camera/         Dart interface and native plugin
    features/
      f1_calibration/  f2_parent_home/  f3_fun/  f4_gaze/  f5_clinician/  f6_acuity/  f7_content/  f8_stereo/  f9_games/
  app/
    binocula/                Flutter app: composition root, feature list, flavors (dev, pilot, release)
  tools/
    devices/                 generate_profiles.py (display profiles; --check in CI)
    golden/                  golden generation and diff
    killtest/                ledger durability harness (adb and xcrun scripts, smart-plug power cut)
    lint_deps/               dependency and network-import rule checker
  .github/workflows/
```

---

## 11. Testing and quality strategy

### 11.1 Pyramid

| Level | Core | Features |
|---|---|---|
| Unit (Dart) | Ramp, dose classification, hash chain, geometry, schedulers: 90 percent line coverage, 100 percent on ramp, ledger and geometry | 85 percent, 100 percent on anything feeding the ledger |
| Contract | Kit conformance suite every feature must pass; engine and camera platform-interface conformance for both implementations | run in feature CI |
| Golden | both engines vs CPU reference on 24 pairs on all 6 reference devices | each catalogue stage adds pairs |
| Integration | 30-minute synthetic session; ledger reconciles to the second; both platforms | feature plus Core with only that feature on |
| Performance | section 9 budgets on real devices nightly (Firebase Test Lab for Android, a device rack for iOS) | stage budgets |
| Durability | random kill via adb and xcrun; power cut via smart plug on one device per platform | same with feature on |
| Security | static analysis, dependency audit, database unreadable without key, parent-gate bypass attempts, network-import lint | threat model delta |
| Accessibility | TalkBack and VoiceOver labels, large text on parent screens, Reduce Motion, contrast (R6) | same |
| Usability | moderated rounds with 5 to 8 children and parents, consented; observe start, pause, finish | for each child-facing feature |
| Clinical sanity | paediatric ophthalmologist or orthoptist reviews defaults and copy before each gate | same |

### 11.2 Fixing policy

No gate passes with open severity 1 (safety, data loss, therapy not as prescribed) or severity 2 (lag, crash, wrong figures) defects. Severity 3 may be deferred with a ticket. No feature starts until the previous gate report is signed in `docs/gates/`.

### 11.3 Continuous integration

Pull request: analyse, unit and contract tests, dependency and network lint, schema validation, golden tests on emulator and simulator at relaxed tolerance. Nightly: device golden, performance, durability and battery suites on the reference matrix. Weekly: accessibility and security scans.

### 11.4 Core exit gate (Phase 1)

- All Core suites green on the 6 reference devices; both engines match goldens.
- Budgets met for tier 1 and tier 2.
- Two-week dogfood: 10 adults, 20 sessions each, mixed phones and tablets, imported content; zero severity 1 or 2 open.
- One usability round with children on the session shell, on a phone and a tablet.
- Clinician review of prescription defaults, ramp, mask parameters, distance targets and copy.
- Threat model v1, risk register v1, decision log current. Gate report signed.

### 11.5 Generic feature exit gate

- Coverage floors met; Kit conformance green.
- Core suites still green with the feature enabled on all reference devices; no regression in frame time, memory or start-up.
- Flag defaults on only after the gate; kill-switch tested.
- Threat model and privacy review for new data.
- Usability round if child-facing; clinician review if it touches dose, safety or prescription.
- Gate report in `docs/gates/F<n>.md`.

---

## 12. Regulatory posture during development

Built as a future Class II (US) and Class IIa (EU) software medical device (R1, R2). Day-one habits: requirement IDs on every story and test; a risk register (ISO 14971 style) seeded with wrong-eye configuration, over-aggressive ramp, unnoticed fellow-eye loss, unreported diplopia, over-counted dose, phone held too close, data breach, child distress; ADRs; a usability engineering file (IEC 62366-1) built from the usability rounds; no efficacy claims in copy or store listings until a study exists (S4). Store compliance: Apple Kids Category and Google Play Families policy checklists kept in `docs/design/store-compliance.md`.

---

## 13. Risks and open decisions

| Item | Risk or question | Plan |
|---|---|---|
| Two native engines | Drift between Metal and GLES behaviour | One spec, CPU reference, goldens on device, 3,000-line cap, shared test harness |
| Android variety | Density reports and codec behaviour differ by model | Stored per-device profiles in `Specs/devices`, F1 physical size check for unknown devices, tier-2 30 fps lock |
| Phone screen size | Small screens shrink mask features and tempt children to hold the phone close | Degrees-based geometry, 5.5-inch floor, distance defaults, F4 live distance, propping guidance |
| Contrast policy | Ramp vs fixed unsettled | Clinician setting; conservative ramp default; log everything |
| Mask parameters | Coverage and rotation are informed guesses from secondary sources | Tune with an orthoptist; prescription parameters |
| Anaglyph crosstalk | Cheap glasses vary | F1 calibration; recommended glasses model in the box |
| Gaze accuracy on phone cameras | Degrees, not pixels | Central blur sized to tolerance; graceful fallback |
| Flutter texture path | Any extra copy would cost frames on tier 2 | Zero-copy acquire on both platforms; measured in Phase 1 week 1 as a spike before committing further |
| Content | Without a library, adherence suffers | Local import in Core; licensing starts in parallel |
| Clinical partner | A pilot needs a clinic | Outreach during Phase 1 |

---

## 14. Immediate next steps

1. Confirm D1 (Flutter plus two thin native engines) and the minimum device line.
2. Phase 0: write `Specs/` (schemas, render spec with goldens and the Python CPU reference, ramp vectors, Kit v1.0, device tiers). Done; see `docs/gates/phase0.md`.
3. Scaffold the monorepo in section 10 with empty packages, CI and the lint.
4. **Week-one spike:** prove the zero-copy decode-to-shader-to-Flutter-texture path at 60 fps on a Pixel 6a and an iPhone 12 before building anything else on top. If it fails on Android, the fallback is a native full-screen view (Platform View) for playback with Flutter overlays, which the design accommodates without changing any contract.
5. Build the Core in order: Store and Security, Ledger with kill test, Geometry, Therapy Engine with ramp tests, the two engines with golden tests, Session Shell, Kernel and Kit. The Dart modules (all but the engines and the shell) are done; see `docs/gates/phase1-core.md`.
6. Run the Core gate. Only then start F1.
7. The Dart logic of F1 to F9 is built and tested headless (see `docs/gates/F1.md` to `F9.md`). The remaining work, all of it on screens, GPUs, cameras, networks and devices, is planned in `app-shell-plan.md`.
