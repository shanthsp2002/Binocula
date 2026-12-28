# Shell (`binocula_shell`)

The Flutter-free composition root of the app (docs/design/app-shell-plan.md, workstreams A, B.4 and C). The Flutter package in `app/binocula` implements the ports here over its plugins and draws the screens; everything else about starting the Core, listing the features, planning a day and running a block is in this package, tested headless against the real Core and all nine features.

Status: built and tested (21 tests). The platform adapters in `app/binocula/lib/src/adapters.dart` are stubs until the plugins are chosen; the screens are open.

| File | What it does |
|---|---|
| `lib/src/ports.dart` | The ports the app implements: `EnginePort` (a subset of `DichopticEngine`), engine reports, `DeviceDescription`, `SpecAssets`, `LifecycleEvent` |
| `lib/src/engine_driver.dart` | `EngineRenderDriver`: the Core's `RenderDriver` and the Kit's `StageController` over one engine, folding requested stages into every parameter set and honouring drops; `ShellStageController`: the Kernel's controller for the whole app, recording between sessions and replaying into the next driver |
| `lib/src/bootstrap.dart` | `Bootstrap.start`: database, install keys, ledger, device geometry (saved, profile or computed), validator, Kernel with the Core defaults; `AppRuntime.bindChild` wires the prescription provider, intake and safety pauses; `DeferredPrescriptionProvider` lets a child created in onboarding reach a Kernel built before it existed |
| `lib/src/feature_set.dart` | The nine features with the inputs each needs, in registration order; `loadInto` loads them and restores each one the Kernel enabled |
| `lib/src/day_planner.dart` | `DayPlanner.plan`: the therapy gate, today's dose and next block length from the ledger, and the once-a-day contrast decision stored in `core_contrast_state` with `ContrastChanged` ledgered |
| `lib/src/session_coordinator.dart` | `SessionCoordinator.start`: a `SessionEngine` over the driver with sensors and stages attached; `BlockHandle`: pause, resume, stop, content continuation and the lifecycle rules of design 5.10 (resume window, calls) |

## Rules it keeps

- **No decisions in adapters.** The engine port is a one-to-one mapping; the driver merges stages and nothing else.
- **The Core decides.** Gate, block length, contrast and every ledger event are the Core's; the planner only gathers inputs and persists the day's decision.
- **Difficulty is a report.** Any `AdverseEventReported` since the last contrast decision is the ramp's `difficultyReported`.
- **The ledger is flushed before it is read**, because it batches writes.
- **One block at a time**, released on every path: completion, stop, timeout, fatal failure, start failure.
