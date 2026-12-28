# binocula_core

The Core of Binocula: pure Dart, no Flutter, no network. It owns the therapy
engine, the geometry converter, the dose ledger, local storage with security,
and the kernel that loads plug-ins. Everything else is a feature package
built on `binocula_kit`.

Every public type and function carries a doc comment, and every file opens
with a header saying what it is for and where it sits. Start with
`lib/binocula_core.dart` for the module map.

## Modules

| Folder | What it does | Tested against |
|---|---|---|
| `src/common` | `SystemClock`, `FakeClock`, timestamp formatting | unit tests |
| `src/store` | `CoreDatabase` (SQLite, WAL, `synchronous=FULL`, migrations per namespace), the Core schema v1, `NamespacedStore` for feature settings, `ChildProfileStore` | unit tests, open-with-wrong-key test |
| `src/security` | `KeyStore` interface and in-memory implementation, install key and fingerprint, `ParentGate` (PBKDF2 PIN, lockout) | unit tests |
| `src/ledger` | canonical JSON, hash chain, the append-only `Ledger` with batched flush and head mirror, `computeDailySummary` | `Specs/schemas/examples/ledger_chain.json` reproduced byte for byte; kill test (SIGKILL mid-write, at most one second lost) |
| `src/geometry` | `TherapyGeometry` constants, `DisplayProfiles`, `computeDeviceNumbers` for unknown devices, `GeometryService` (live distance, pixels per degree, nudge and pause advice) | all 30 profiles in `Specs/devices/display_profiles.json` reproduced to the stored digits |
| `src/therapy` | `Prescription` and policies, `nextContrast` ramp, `generateMask` (float32-exact), `EngineParams` builder, `planBlockMinutes`, `SessionEngine` state machine, `PrescriptionStore` and the default `LocalPrescriptionProvider`, `SafetyPauseRegistry`, `checkTherapyGate` | all 25 ramp vectors and the 30-day scenario; every golden mask bit-exact; every event, session row and parameter set validated against the schemas |
| `src/kernel` | `Kernel` (feature loading, isolation, capabilities, Core listeners), `EventBus` with watchdog, `CoreScheduler` (quiet hours, caps), `SensorHub` (feature attention and distance streams into the attached session; `context.geometry`), `LedgerExporter` and `FeatureSecretStore` (`context.ledgerExport`, `context.secrets`), `SpecSchemaValidator`, `FeatureStateStore`, stage handles, semver ranges | lifecycle, isolation, watchdog and scheduler tests |

## Running the tests

```bash
cd packages/binocula_core
dart test
```

The kill test is tagged `kill` and takes a few seconds; `dart test -x kill`
skips it. Tests read fixtures from `Specs/` by walking up from the working
directory, so run them from inside the repository.

## What the Core does not do

- It never draws. Masks are generated here as RG8 bytes and uploaded through
  `RenderDriver`; everything else the engine needs is an `EngineParams` JSON
  document. The native engines live in `packages/binocula_engine`.
- It never reads the file system. Schema documents for validation are passed
  in by the app from its bundled assets.
- It never talks to the network. Features that do declare it in their manifest.
