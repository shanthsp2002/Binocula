# Shell gate report: the first screens

Date: 29 December 2026, F1's view added 30 December. Outcome: **a parent can set up a child, a PIN and a local prescription, import content, and a child can run a block from Play to the finish screen, on a real in-memory runtime under the Flutter widget tester; the engine, camera and platform adapters are still stubs.**

This is the second shell deliverable of `docs/design/app-shell-plan.md` (the screens of workstreams C and D, without the feature views of F). Flutter 3.50 was installed for it, so the wrapper that `shell-dart.md` could not analyse is now analysed and tested.

## What was built

Two layers, so the rules stay testable without a device (design 5.10):

| Screen model (Flutter-free, `packages/binocula_shell/lib/src/flows`) | Screen over it (`app/binocula/lib/src/ui`) |
|---|---|
| `ChildDraft`: nickname, avatar, birth month and year, eye; validation with the designed-for age band as advice, not a block | `parent/child_setup_screen.dart` |
| `PinFlow`: set-up, confirm and unlock modes over `ParentGate`, 4 to 6 digits, failures left and lockout | `parent/pin_screen.dart` |
| `Preflight`: glasses, distance for this device, brightness target, landscape; the viewer variant drops the distance tile | `child/preflight_screen.dart` |
| `StartState`: today's ring, minutes done and prescribed, the next block's length, blockers mapped to child or parent action | `child/start_screen.dart` |
| `choicesFor` and `contentRefFor`: the library filtered to the child's age and ordered by fit to the block | `child/content_picker_screen.dart` |
| `LocalPrescriptionDraft`: dose bounds, defaults by age, block bounds, starting contrast, blur; builds a `Prescription` with the device's therapy geometry | `parent/prescription_screen.dart` |
| `SessionCoordinator` (already there) plus a per-tick stream on the block handle | `child/session_screen.dart`: texture, ring, pause, resume and stop, next-content prompt, lifecycle to the handle |
| `DayPlanner` (already there) | `parent/parent_home_screen.dart` with F2's week bars when the feature is on; `child/finish_screen.dart` |
| `LocalContentSource` (Core) | `parent/library_screen.dart`; `parent/features_screen.dart` lists the device and each feature's status |
| `CalibrationStatus`, `calibrationInputsFor`, `CalibrationWizard` (words and progress), `CardOutline`, `geometryAfterCalibration` over F1's `CalibrationFlow` | `parent/calibration_screen.dart` (the wizard: glasses, patches, check, brightness, card outline, distance) and the calibration card on `parent/features_screen.dart` |

`app/binocula/lib/src/services.dart` is the one object the screens talk to: it owns the runtime, planner, coordinator and feature set, and is what the tests construct over an in-memory database. `packages/binocula_shell/lib/testing.dart` holds the fake engine port both the shell's and the app's tests use.

## Verified by

| Suite | Count | Covers |
|---|---|---|
| `binocula_shell/test/flows/flows_test.dart` | 18 | every model above, including the lockout, the viewer pre-flight and the age filter |
| `app/binocula/test/first_run_test.dart` | 1 | first launch to the start screen with the child saved and the gate icon present |
| `app/binocula/test/parent_flow_test.dart` | 2 | PIN set-up, the no-prescription blocker, saving a prescription, Play appearing; wrong PINs counting down to lockout |
| `app/binocula/test/session_flow_test.dart` | 2 | Play, pick, pre-flight, a minute of engine reports ticking the ring, pause, resume, stop, the finish screen and the ledger's event types; backgrounding pauses and a quick return resumes |
| `binocula_shell/test/flows/calibration_setup_test.dart` | 10 | status wording, inputs from a known and an unknown device, the wizard's words per step and filter, both warnings, the outline's bounds and tolerance, geometry recomputed and confirmed for an unknown device and left alone for a known one |
| `app/binocula/test/calibration_flow_test.dart` | 2 | on an unknown device: gate, features, the whole wizard with the outline widened 6%, the status card, `computedConfirmed` geometry persisted, the capability's record and `CalibrationUpdated` in the ledger; glasses that cannot be corrected warn and still finish on a known device |

```
flutter analyze --no-fatal-infos (app)            No issues found
flutter test (app)                                 7 passed
dart test binocula_shell                           49 passed; f1_calibration 21; whole workspace green (kit 3, core 175, integration 21, F1 to F9)
dart analyze --fatal-infos kit core features shell integration   No issues found
python3 tools/check_all.py; dart format --set-exit-if-changed    passed
```

## Found on the way

- **Awaiting a broadcast subscription's cancel stalls under a fake clock.** `StreamSubscription.cancel()` on a broadcast stream returns a future completed in Dart's root zone; awaited from the widget tester's zone it resumes only when the real event loop turns, which is after the test's next assertion. The engine driver's `close` no longer awaits it. Nothing changes on a device, where there is no fake zone.
- **The session screen's one-second timer kept the tester from settling.** The handle now exposes a `ticks` stream fired after each engine statistics sample, and the screen redraws on that instead of a timer. Fewer redraws on device too.
- **Schema-valid ids.** The Core's schemas require UUIDs for every id; the first test fixtures used short labels and the Kernel refused `PrescriptionUpdated`. Fixtures now use UUID-shaped ids, and the app's `newUuid` is a real version-4 generator.
- **Flutter 3.50 deprecates `flutter/material.dart`** for the `material_ui` package; the app imports the latter everywhere.
- **F1 threw on glasses that leak too much** (found by the wizard's tests, fixed in F1; see `F1.md`).
- **Build hooks under the widget tester.** `sqlite3` is built by Dart build hooks; a killed test run leaves `.dart_tool/hooks_runner/**/.lock` behind and the next run waits on it silently. Delete the lock files if `flutter test` prints nothing for minutes.

## Not done, by design or by environment

- **Feature views (workstream F)**: F2's reminder and acknowledgement settings, F4's consent and accuracy, F5 pairing, F6 checks, F7 parental controls, F8 viewer choice; the features screen shows status and F1's card only.
- **Platform adapters**: still the stubs `shell-dart.md` lists; `pickVideo` and `platformEngine` throw `UnimplementedError`, which the library screen reports as a notice.
- **Look and motion**: placeholder colours and avatar glyphs; no Rive or Lottie; Reduce Motion is read but only shortens durations.
- **Device checks**: nothing here has run on a phone; the plan's spike and gates stand.
