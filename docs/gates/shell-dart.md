# Shell gate report: the Dart composition root

Date: 28 December 2026. Outcome: **the Flutter-free part of the composition root is built and tested against the real Core and all nine features; the Flutter wrapper was written blind and later analysed and tested (see `shell-ui.md`); the platform adapters are stubs.**

This is the first deliverable of `docs/design/app-shell-plan.md` (workstreams A, B.4 and the logic of C). It is not a feature and has no flag; it is the glue the plan's section 4 sketched, now real.

## Deliverables

| Deliverable | Location | Verified by |
|---|---|---|
| Contrast decisions persisted per child and day | `binocula_core/lib/src/therapy/contrast_state_store.dart` | `test/therapy/contrast_state_store_test.dart` (Core now 175 tests) |
| Engine adapter and app-wide stage controller | `binocula_shell/lib/src/engine_driver.dart` | `test/engine_driver_test.dart`: stages folded into schema-valid parameter sets, updates and disables, drops disable the stage and report once, reports mapped, recording and replay across sessions |
| Bootstrap | `lib/src/bootstrap.dart` | `test/bootstrap_test.dart`: known device from its profile, unknown device computed, confirmed geometry kept, permissive mode keeps the schema validator for prescriptions, binding a child wires the deferred prescription capability and pauses, all nine features load enabled and restore, age in whole years |
| Feature list | `lib/src/feature_set.dart` | same |
| Day planning | `lib/src/day_planner.dart` | `test/day_planner_test.dart`: no prescription, first day initial contrast decided once, qualifying yesterday steps up and ledgers `ContrastChanged` with dose shortening the block, a symptom steps down, a changed policy holds, open pause and a finished day stop a start |
| Session coordination | `lib/src/session_coordinator.dart` | `test/session_coordinator_test.dart`: a full block through the real `SessionEngine` with the engine's statistics ticking dose, F9's vignette reaching the engine through the Kernel's controller and a drop ledgered, completion releasing everything, background within the window resuming and beyond it closing, a call holding the block, child pause and stop, content ending asking for more, non-fatal and fatal failures, refusal before any engine when the plan forbids a start; every event schema-valid and the ledger verifying |
| Flutter wrapper | `app/binocula/lib/main.dart`, `lib/src/adapters.dart` | analysed and exercised by the widget tests once Flutter was installed; see `shell-ui.md` |

## Checks run at the gate

```
python3 tools/check_all.py                                                 all checks passed
dart analyze --fatal-infos kit core features shell integration             No issues found
dart format --set-exit-if-changed packages app                             0 changed
dart test: binocula_shell 21, binocula_core 175, every other package green
```

## Decisions recorded

- **A pure-Dart shell package.** The design put the composition root in the Flutter app. Splitting the Flutter-free part into `packages/binocula_shell` lets every rule of design 5.10 be tested without a device; the app keeps only widgets and adapters.
- **Stages are folded by the driver.** The Core builds parameters with stages off; the driver merges requested stages and marks drops, so features see the truth through `isActive` and the engine sees one parameter set.
- **A deferred prescription capability.** The Kernel takes its Core defaults at construction and a child may not exist at first launch; the deferred provider delegates once a child is bound.
- **Difficulty is any symptom report** since the last decision, until the clinician review of the ramp says otherwise.
- **Content ending is not the block ending.** Dose is time; the block pauses and asks for the next content.

## Found on the way

- **The camera plugin contract and F4 disagreed.** The Phase 0 `BinoculaCamera` gave a distance estimate and a gaze point; F4's `FaceSource` wants the interpupillary pixel distance, face centre and iris offsets with the camera intrinsics, and estimates distance itself. Fixed the same day: the plugin contract now carries exactly F4's numbers plus the intrinsics, design 5.5 says so, and the adapter is a one-to-one mapping (see `docs/gates/camera-contract.md`).

## Not done, by design or by environment

- **Platform adapters**: secure storage, notifications, pinned portal client, catalogue HTTPS, downloads, device description, database path, UUIDs. Each is a stub that says so.
- **Screens** of workstreams C, D and F: the first set of C and D followed in `shell-ui.md`; F's feature views remain.
- **Engines, spike, device gates**: as the plan.
