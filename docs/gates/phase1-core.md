# Phase 1 Core gate report: Dart modules

Date: 27 December 2026. Outcome: **Dart Core complete and verified against every Phase 0 fixture; the device-dependent half of the Core gate (section 11.4 of the design document) is open and listed below.**

Phase 1 builds the Core in the order fixed by the design: Store and Security, Ledger with kill test, Geometry, Therapy Engine with ramp tests, the two native engines with golden tests, Session Shell, Kernel and Kit. This report covers everything that is pure Dart. The native engines and the Flutter Session Shell need a Flutter SDK and physical devices, which this build container does not have.

## Deliverables

| Module | Location | Verified by |
|---|---|---|
| Store and Security: SQLite with WAL and `synchronous=FULL`, per-namespace migrations, Core schema v1 (10 tables, append-only triggers on the ledger), namespaced feature settings, key store, install key fingerprint, parent gate with PBKDF2 and lockout | `packages/binocula_core/lib/src/store`, `src/security` | 12 unit tests, including wrong-key open, migration gap detection, lockout timing with a fake clock |
| Dose Ledger: canonical JSON, SHA-256 hash chain, batched one-second flush, head mirrored in the key store, verification, crash recovery (open session detection), daily summaries | `src/ledger` | The three-row example chain in `Specs/schemas/examples/ledger_chain.json` is reproduced byte for byte; 9 behaviour tests; kill test: a writer process is sent SIGKILL mid-stream and the survivor shows an intact chain, no committed row lost and at most one second of rows missing |
| Geometry: constants from `therapy_geometry.json`, display profiles, unknown-device computation, live distance service with nudge and pause advice | `src/geometry` | All 30 stored profiles recomputed from diagonal and resolution to the stored digits, reason strings included; 5 service tests; device geometry JSON validated against its schema |
| Therapy Engine: prescription models, daily contrast ramp, mask generator, engine parameter builder, block planner, session state machine | `src/therapy` | All 25 ramp vectors and the 30-day scenario; every golden mask in `Specs/render/goldens` matched bit for bit (blobs, bars, patches, hard and soft edges, cross-fade previous masks); 10 session tests covering ticks, attention folding, pauses, interruptions with the 10-minute window, the distance watchdog, mask rotation and cross-fade; every ledger row, session row and engine parameter set validated against the schemas |
| Kernel: feature loading, manifest and Kit-range validation, kill switch, isolated migrate and register, undeclared-extension enforcement, capability registry with Core defaults and duplicate detection, typed event bus with per-feature queues and the 50 ms / 500 ms watchdog, schema validation of every published event | `src/kernel` | 19 tests, including the isolation test: a feature whose handlers throw on every event is loaded while a full one-minute session runs to completion with an intact ledger |

## Checks run at the gate

```
python3 tools/check_all.py                       all checks passed
dart analyze --fatal-infos kit core features     No issues found
dart format --set-exit-if-changed packages app   0 changed
dart test, 11 packages                           all passed
  binocula_core                                  154 tests (store 6, security 6, ledger 13, geometry 38, therapy 67, kernel 19, smoke 5)
```

## Defects found and fixed during the phase

- The Dart `roundTo` used round-half-away-from-zero where the Python generator uses round-half-even; one profile differed in the last digit. Fixed by implementing half-even rounding; all 30 profiles now agree.
- The mask generator had to reproduce the reference's float32 arithmetic step for step (distance, smoothstep, modulo for bars) before the goldens matched; the first double-precision version differed on edge pixels. The reference, not the Dart, is normative, so the Dart was changed.
- The session engine rotated a mask in the same tick that completed the block, uploading a texture nobody would see. Completion is now checked before rotation.
- The `sqlite3` package deprecated `dispose`; `close` is used.

## Not done in this phase, by design or by environment

- **Native engines** (Metal; GLES 3 with ExoPlayer) and their golden tests against `Specs/render/goldens`: need Xcode and Android toolchains and devices.
- **Session Shell** (Flutter): the child-facing screens and the app-side `RenderDriver` adapter to `DichopticEngine`. The Core exposes everything the shell needs (`SessionEngine`, `EngineParams`, `StageController`, `Kernel`).
- **Week-one spike** (zero-copy texture path at 60 fps on a Pixel 6a and an iPhone 12).
- **Device gate items** from section 11.4: suites green on the six reference devices, tier budgets, two-week dogfood, usability round, clinician review (the five items listed in the Phase 0 report still stand), threat model v1.
- The Core defaults for `prescription` and `contentLibrary` capabilities are supplied by the app (they need UI and the file picker); the Kernel accepts them as constructor arguments.

## Decisions recorded

- The Kernel validates payloads through a `SchemaValidator` the app constructs from bundled schema assets; the Core never reads the file system. Release builds may install `PermissiveValidator` once the suites prove the shapes.
- Launch-time failures (`migrateFailed`, `registerFailed`, `kitIncompatible`, ...) are retried at the next launch; only the kill switch persists as disabled. Both are visible in `core_feature_state.last_error`.
- A feature whose handler throws is logged and kept; it is disabled after 20 throws in one launch. Cancellations (over 500 ms) disable after three, as the Kit says.
- Asynchronous handlers reach the watchdog through `onAsync` on the Kernel's registry; adding it to the Kit interface is a 1.1 change.

## Decision

The Dart Core is frozen for feature work to start against it; the engines and shell are built next on devices, and the device half of the gate is run then. Specifications remain at their Phase 0 versions; no fixture was changed.
