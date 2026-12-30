# Binocula app shell plan

Date: 28 December 2026. Status: proposed. Companion to `binocula-system-design.md` (sections 5.4, 5.5, 5.10, 9, 11) and the gate reports in `docs/gates/`.

## 0. Where things stand

Everything that can be built and tested without Flutter or a device is built and tested: the Kit contract, the Core (kernel, therapy engine, geometry, ledger, store, security, scheduler, display modes, content catalogue) and the Dart logic of all nine features, with 344 tests across the workspace and a gate report each. What does not exist yet is everything that touches a screen, a GPU, a camera, a network or a platform API. This plan is the list of that work, drawn from the "Not done" sections of every gate report, ordered so that the Core gate (design 11.4) can be run as early as possible and the features' screens follow without waiting on each other.

| Exists (Dart, tested) | Shell must add |
|---|---|
| `Kernel`, `loadFeatures`, flags, kill switch, event bus, capabilities, `content`, `displayModes` | A composition root that boots it with real storage, keys, schemas and the feature list |
| `SessionEngine` driving a `RenderDriver`, `EngineParams`, `StageController`, `SessionPlan`, `checkTherapyGate`, `nextContrast` | The two native engines, the `RenderDriver` adapter, the session screens and the interruption handling |
| `GeometryService`, `DeviceGeometry` (profiles, computed, `inViewer`) | Reading the platform's pixel density and the device model at start-up |
| `Ledger` with hash chain and batching, `CoreDatabase` with migrations | SQLCipher on device, the kill harness |
| `ParentGate`, `KeyStore` interface | PIN screens, biometrics, Keychain and Keystore storage |
| `CoreScheduler` behind `NotificationBackend` | The notification and background-work plugins |
| Every feature's flows, stores, gates and events behind small interfaces (`FaceSource`, `PortalTransport`, `CatalogTransport`, `Downloader`, `DisplayModeEncoder`, `ContentSource`) | Thin platform adapters for each interface and the screens over each flow |

**Progress.** The Flutter-free part of workstreams A, B.4 and C is built and tested as `packages/binocula_shell`; see `docs/gates/shell-dart.md`. The Flutter wrapper and stub adapters are in `app/binocula`. The first screens of C and D (child set-up, PIN, start, picker, pre-flight, session, finish, parent home, local prescription, library, features) are in `app/binocula/lib/src/ui` over screen models in `binocula_shell/lib/src/flows`, with widget tests over a real in-memory runtime; see `docs/gates/shell-ui.md`. F1's view (workstream F) followed: the calibration card and wizard, with the screen check feeding the Core's geometry.

## 1. Principles for the shell

1. **The Core and the features do not change.** The shell binds to the APIs the gate reports list. Where a screen needs something the logic does not expose, the fix is a small, tested addition to the package, never logic in a widget.
2. **Thin adapters.** Every platform plugin sits behind one of the existing interfaces and holds no decisions: the camera plugin returns numbers, the transport returns bytes, the downloader moves files, the engine renders what `EngineParams` says.
3. **One composition root.** `app/binocula/lib/main.dart` is the only place that knows which features exist, what each needs (child age, amblyopic eye, device id, transports) and which Core defaults to supply. Everything else reaches the Core through the Kernel it is handed.
4. **Budgets before beauty.** The spike and the engines come first; nothing is built on the render path until it holds 60 frames a second on the tier-1 devices (design 9.2).
5. **Gates still gate.** The Core gate runs before any feature screen ships; each feature's screens ship behind the flag its gate report already describes.

## 2. Workstreams

### A. Bootstrap and composition root

Deliverables:
- `CoreDatabase` opened on the SQLCipher build of `sqflite` (or `drift`, decided in A.1) with the key from platform secure storage; `KeyStore` over `flutter_secure_storage` with hardware backing where available; the chain head mirrored as the Core already does.
- `SpecSchemaValidator` built from the bundled `assets/specs` (`tools/sync_app_assets.py` keeps them current); `PermissiveValidator` in release builds once suites prove the shapes.
- Device start-up: platform model and pixel density to `DeviceGeometry.fromProfile` or `DeviceGeometry.computed`; the therapy-allowed check that disables therapy mode on rejected hardware with the parent screens still working.
- Core defaults: `LocalPrescriptionProvider` and `LocalContentSource` constructed here and passed to the Kernel; the `RecordingStageController` replaced by the engine-backed one from B.
- Feature list in registration order with each constructor's inputs (section 4), `loadFeatures`, then each feature's `restore()`; flags read from `core_feature_state`, default off until the feature's gate.
- App lifecycle: background, lock and incoming call routed to the session shell (C); a clean `Kernel.shutdown` on exit.
- Flavors `dev`, `pilot`, `release`; the `flutter` CI job running analysis and the widget tests.

Exit: the app boots on all six reference devices with every feature loaded and disabled, the Kernel log shows no launch-time failures, and cold start to Home is under 2.0 s on tier 1 and 3.0 s on tier 2.

### B. Week-one spike and the native engines

The brief for the two platform teams is `docs/briefs/native-engines.md`. Deliverables, in order:
1. **The spike** (design 14.4): decoded video frame to shader to Flutter `Texture` with zero copy at 60 fps for 30 minutes on a Pixel 6a and an iPhone 12, with Impeller on both. Fallback if Android fails: a Platform View for playback with Flutter overlays; no contract changes.
2. **Engine iOS** (Swift, Metal, `AVPlayerItemVideoOutput`, `CVMetalTextureCache`) and **Engine Android** (Kotlin, GLES 3, Media3 ExoPlayer to an external OES texture), each about 3,000 lines excluding shaders, implementing the pipeline of design 5.4: contrast about the running mean, the uploaded RG8 mask with cross-fade, the three catalogue stages with budgets, the `anaglyph` and `splitStereo` encoders (RENDER.md sections 7.1 and 7.2; F8's `layout.dart` is the reference for 7.2).
3. **Golden harness**: all 24 cases in `Specs/render/goldens` run on device through the Dart `binocula_engine` interface, within 2 of 255 per channel on device and 4 on emulators; the F8 cases 21 to 23 included.
4. **`RenderDriver` adapter**: `DichopticEngine` to the Core's `RenderDriver` (mask upload, `setParams`, play, pause); engine events to `EngineStatsSample` once a second, `StageDropped` to the `StageController` and the Kernel, position to the shell.
5. Stats and budgets: GPU time per frame, frame time p95, the 30 fps lock on tier 2.

Exit: goldens green on both engines on the six devices; budgets of design 9.2 met in a 30-minute playback; the design's engine size discipline kept.

### C. Session shell

Deliverables:
- **Start screen**: Play character, avatar, today's ring from `computeDailySummary`; the picker right after Play, listing `kernel.content` with F7's `pick` when the library is enabled and the fit for the planned block.
- **Pre-flight** (parent, one tap each): glasses on, distance illustration for this device's default distance (or F8's viewer flow), brightness to the profile's target fraction, rotate to landscape.
- **Block planning**: `checkTherapyGate` (prescription valid today, no open safety pause, device allowed), `proposeBlock` from the prescription's bounds and today's dose, capped by F8's rules in a viewer; `nextContrast` once per calendar day at first start.
- **In session**: full-screen `Texture`, thin progress ring, large pause button; `SessionEngine.tick` once a second from engine position, `checkDistance` once a second, `attentionSample` and `distanceSample` from the Kernel's sensor hub when F4 is enabled, `advanceCrossFade` per frame during rotation; F4's distance nudge and F3's overlay in their slots.
- **Interruptions**: background or lock pauses and closes the block; return within 10 minutes resumes, otherwise the remainder is a new block; an incoming call ends the block cleanly; notifications suppressed with the platform hints.
- **End**: the finish moment, then the session-end slots (F3 stickers, F9 card), back to the parent.
- Phone specifics: landscape lock, edge-protected system gestures, volume and brightness held in the calibrated band, Reduce Motion honoured.

Exit: a child can run a prescribed day of therapy on imported content on every reference device with every feature off; tap to video under 1.5 s on tier 1; the ledger shows the day exactly; the kill harness loses at most one second.

### D. Parent gate and screens

Deliverables:
- PIN screens over `ParentGate` (4 to 6 digits, biometrics as convenience, the Core's lockout), required for settings, prescription, exports and anything that leaves the device.
- **Child profile** entry (nickname, avatar, birth month and year, amblyopic eye) and the local prescription entry behind the gate.
- **Home** from F2's `DashboardSnapshot`: ring, 7-day bars, streak, next follow-up, pause banner, one-tap reports and pause clearing (which the Core refuses for clinician-only pauses).
- **Settings** as a column of feature slots, each over its feature's status method: F1 calibration wizard and status, F2 reminder time and prescription acknowledgement, F4 accuracy readout and camera consent, F5 pairing, consent, sync status and audit view, F6 clinic baselines and the check flow, F7 parental controls and downloads, F8 viewer choice and IPD entry.
- Content import through the system file picker into `LocalContentSource`; the parent's diagnostic log export.

Exit: every setting a gate report names is reachable, behind the gate, with touch targets of at least 64 logical pixels; no reading required on any child-facing screen.

### E. Platform adapters

One adapter per interface, each a few hundred lines with no decisions in it:

| Interface (package) | Adapter | Notes |
|---|---|---|
| `NotificationBackend` (Core) | `flutter_local_notifications`, `workmanager` | Quiet hours and caps stay in `CoreScheduler` |
| `FaceSource` (F4) | `binocula_camera`: ML Kit Face Detection and MediaPipe Face Landmarker on both platforms, ARKit where available; contract aligned with F4 (`docs/gates/camera-contract.md`), brief in `docs/briefs/camera-plugin.md` | Numbers only; frames never leave the plugin; distance computed by F4; under 15 percent of one core |
| `PortalTransport` (F5) | Pinned TLS 1.3 client | The only network code besides F7's; pins reviewed at the F5 device gate |
| `CatalogTransport`, `Downloader` (F7) | HTTPS fetch with etag; background downloads with DRM licence persistence | Verification stays in F7 |
| `DisplayModeEncoder` (F8) | none: the engines read the `encoder` object | F8 computes it |
| `KeyStore` (Core) | `flutter_secure_storage` | Hardware-backed where available |
| Brightness, volume, orientation, Do Not Disturb hint, file picker | small plugins or platform channels | Used by C and D |

Exit: each adapter has a contract test against its interface's fake, and the lint still fails any Core or feature import of network or platform code.

### F. Child-facing feature views

All thin views over flows that already exist and are tested:
- F1: **done** (`shell-ui.md`): the wizard rendering `patchColors()`, the draggable card outline, the distance illustration; `measuredPxPerCm` applied to `DeviceGeometry` with `confirmedByUser` for unknown devices.
- F3: the companion overlay (static poses under Reduce Motion, 2 ms frame budget, no touch interception), the sticker reveal with spoken label, the Home sticker book; companion artwork and 24 stickers as assets.
- F4: the butterfly calibration animation; the privacy indicator while the camera runs.
- F6: LEA shapes and HOTV glyphs drawn to standard proportions from `OptotypeSpec`, the matching card, the distance guide (ruler, or F4's distance when available), the parent-proctored flow.
- F8: the alignment screen from `AlignmentTargets`, the IPD measurement guide.
- F9: Flame scenes for the three games from `RoundPlan` placements, each element drawn to its eye through the engine's dichoptic path; touch input to `RoundResult`.

Exit: each view ships behind its feature's flag only after that feature's device gate items (section 11.5) pass.

### G. Quality, devices and the gates

- The six-device matrix of design 9.1 in a device lab or farm; every Dart suite plus the golden harness, the budget measurements, the kill harness (`tools/killtest`) and the airplane-mode suite run on each.
- Core gate (11.4): suites green on six devices, both engines on goldens, budgets met, two-week dogfood with 10 adults, one usability round with children on a phone and a tablet, clinician review of defaults, threat model v1 and risk register v1 updated, report signed.
- Feature device gates (11.5) per feature as their views land: kill switch on device, no regression in frame time, memory or start-up, privacy review of the new data each gate report names.
- Store readiness: Kids Category and Families policy review, download size under 60 MB on iOS and 40 MB on Android without content, no third-party analytics or crash SDKs.

### H. Studies and product items (outside the shell, but gating features)

| Item | Gates | Owner |
|---|---|---|
| F3 adherence study (arm assignment in the app, export through F5, 40 families, 4 weeks) | F3 default-on | clinical |
| F4 accuracy study (20 children, ground-truth targets) | F4 gate | clinical |
| F6 agreement study against clinic acuity | F6 gate and threshold | clinical |
| F8 comfort check; viewer makers' age and IPD guidance entered as data | F8 gate | product |
| F9 efficacy plan before any game is marked validated | F9 default-on | clinical |
| Clinician portal and API (separate project): pairing, server-side chain verification, prescription signing, dashboards with S1 and S3 alerts | F5 gate | portal team |
| Content licensing and the catalogue signing key ceremony | F7 content | product |

## 3. Sequencing

```
M0  Spike (B.1) ................................ 1 week, two devices, nothing else starts on the render path before it
M1  Bootstrap (A) + engines (B.2-B.5) ........... in parallel; A has no dependency on B
M2  Session shell (C) + parent gate and local prescription (D, Core parts) .... needs A and B
M3  Core gate (G) ............................... needs M2; dogfood and usability run here
M4  Adapters (E) + feature views (F) ............ start as soon as M1 is stable, ship behind flags after M3
M5  Feature device gates (G, per feature) ....... each as its views and study (H) are ready
M6  Pilot flavor to families with a clinician .... after the first feature gates (F1, F2 first; F5 when the portal exists)
```

Critical path: M0, B.2 to B.4, C, G. Everything in E and F can proceed in parallel with C once the Kernel boots, because every feature already runs headless against its fakes.

Order within F, by value and dependency: F1 (needed for the Core's crosstalk matrix) and F2 (the parent cannot run therapy without Home) first; F7 picker next (content choice drives adherence); F3; F4 once the camera adapter passes its budget; F6; F5 when the portal exists; F8; F9 last, after its scenes and only with its study planned.

## 4. The composition root, in outline

```dart
final keys = SecureKeyStore();                       // Keychain / Keystore
final db = CoreDatabase.open(path, migrations: coreMigrations, key: await keys.databaseKey());
final clock = SystemClock();
final ledger = Ledger(db, keys, clock, installKeyFingerprint: await keys.installFingerprint())..open();
final device = await DeviceInfo.geometry();          // profile or computed, confirmedByUser from F1
final profile = await ChildProfileStore(db).current();
final rxProvider = LocalPrescriptionProvider(PrescriptionStore(db), NamespacedStore(db, coreNamespace),
    childId: profile.id, today: () => formatDay(clock.now()));
final local = LocalContentSource(NamespacedStore(db, coreNamespace));
final stages = EngineStageController(engine);        // B.4

final kernel = Kernel(
  database: db, ledger: ledger, clock: clock, keyStore: keys,
  validator: SpecSchemaValidator(await bundledSchemas()),
  stageController: stages,
  scheduler: CoreScheduler(LocalNotificationBackend()),
  coreDefaults: {Capability.prescription: rxProvider},
)..content.addSource('core', local);
rxProvider.sink = kernel;
SafetyPauseRegistry(db, childIdFor: (_) => profile.id).attach(kernel);
PrescriptionIntake(kernel, PrescriptionStore(db), childId: profile.id, validator: validator).attach();

final age = ageYears(profile, clock.now());
final features = <Feature>[
  F1CalibrationFeature(deviceId: device.deviceId, ...geometry inputs),
  F2ParentHomeFeature(newId: uuid),
  F3FunFeature(...),
  F4GazeFeature(faceSource: CameraFaceSource(), ...),
  F5ClinicianFeature(transport: PinnedPortalTransport(), childId: profile.id, random: Random.secure()),
  F6AcuityFeature(newId: uuid, amblyopicEye: profile.amblyopicEye),
  F7ContentFeature(transport: HttpsCatalogTransport(), downloader: PlatformDownloader(),
      publisherKeys: pinnedPublisherKeys, childAgeYears: age),
  F8StereoFeature(childAgeYears: age),
  F9GamesFeature(childAgeYears: age),
];
await kernel.loadFeatures(features);
for (final f in features) await f.restoreIfEnabled(kernel);   // each feature's restore()
runApp(BinoculaApp(kernel: kernel, engine: engine, rx: rxProvider, device: device));
```

Each constructor argument above already exists on the feature; the shell only supplies it. Where a feature's constructor needs something new (a locale, a brightness controller), that is an additive change to the feature with a test, not a widget concern.

## 5. Decisions to take before M1

| Decision | Options | Recommendation |
|---|---|---|
| A.1 database driver | `sqflite` with SQLCipher build; `drift` | `sqflite` plus SQLCipher: smallest, matches the Core's plain SQL; revisit if type safety proves worth the size |
| B.1 Android render path | zero-copy texture; Platform View fallback | decided by the spike, not by preference |
| Impeller | on (default) on both | on; the spike measures it |
| Game engine | Flame; hand-rolled canvas | Flame, as the design says, only for F9 |
| Companion animation | Rive; Lottie | Rive for state-driven poses; Lottie acceptable for stickers |
| Stage controller ownership | engine plugin; shell | engine plugin implements `StageController` directly, so dropped stages are reported where they happen |
| Schema validation in release | strict; permissive | strict in `dev` and `pilot`, permissive in `release` after the suites prove the shapes |
| Screen logic placement | in widgets; in the shell package | every rule a screen applies (draft validation, PIN flow, pre-flight list, start blockers, content fit, local prescription bounds) is a Flutter-free model in `binocula_shell/lib/src/flows`, tested there; widgets only draw and route |
| Material library | `flutter/material.dart`; `material_ui` | `material_ui` (the package Flutter 3.50 moved Material to); the app depends on it directly and imports nothing from `flutter/material.dart` |
| App dependency resolution | publish the workspace packages; path overrides | `dependency_overrides` in the app's `pubspec.yaml` for every workspace package, because features name `binocula_kit` by version and the app sits outside the Dart workspace |

## 6. Risks specific to the shell

- **The spike fails on Android.** The fallback is designed in (Platform View); the cost is overlays in a second layer and a week.
- **Tier-2 budgets.** The 30 fps lock and stage dropping exist in the design; if contrast plus mask alone exceed 12 ms GPU time on a Galaxy A14, the mask resolution drops before the device is rejected.
- **Camera cost.** F4 is the one feature that can break the frame budget; it ships only when the adapter stays under 15 percent of a core with no measurable frame drops.
- **Store policy.** Kids Category and Families rules change; the parent gate and the no-SDK rule are the mitigations, reviewed at G.
- **Studies lag engineering.** F3, F4, F6, F8 and F9 all gate on studies; the plan keeps them behind flags so the Core and F1, F2, F7 can ship a pilot without them.

## 7. Definition of done for the shell

The shell is done when a pilot family with a clinician can: set up the child and the device (A, D, F1), receive or enter a prescription (D, F5 when the portal exists), run every prescribed block of a day on their own content at the budgets (B, C), see the day on Home and in the clinician's view (D, F5), and have every second of dose in a ledger that verifies (Core, G), on all six reference devices, with every other feature behind its flag until its gate passes.
