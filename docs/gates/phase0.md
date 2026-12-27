# Phase 0 gate report: specifications

Date: 27 December 2026. Outcome: **passed, with items for clinical review before the Core gate.**

Phase 0's exit criterion (design document, section 2): every contract the Core and features will be built against is written, machine-checked, and frozen under version numbers, so Phase 1 can begin without an open design question blocking it.

## Deliverables

| Deliverable | Location | Verified by |
|---|---|---|
| 12 JSON Schemas (2020-12) with field descriptions, 12 valid and 11 invalid examples | `Specs/schemas/` | `tools/schemas/check_schemas.py`: all schemas valid, every example as expected |
| Ledger hash-chain rule with a reproducible 3-row example | `Specs/schemas/LEDGER_HASHING.md`, `examples/ledger_chain.json` | Same script recomputes and verifies the chain |
| Contrast ramp specification, reference, 25 vectors and a 30-day scenario | `Specs/contrast/` | `ramp_reference.py --check` |
| Render specification, CPU reference, 24 golden cases (inputs, masks, outputs) | `Specs/render/` | `render_reference.py --check`, visual review of a contact sheet |
| Device geometry data: constants in degrees, 30 device profiles, generator with CI check | `Specs/devices/` | `generate_profiles.py --check` |
| Kit 1.0 contract and version file | `Specs/kit/` | `binocula_kit` test asserts code and contract agree |
| Monorepo: pub workspace, `binocula_kit`, `binocula_core` skeleton, engine and camera plugin interfaces, 9 feature stubs, app composition root | `packages/`, `app/` | `dart analyze --fatal-infos`, `dart format`, 11 packages' tests pass |
| Dependency and network lint; feature scaffold generator | `tools/lint_deps/`, `tools/scaffold/` | Lint passes on the scaffolded tree |
| CI workflow | `.github/workflows/ci.yml` | Mirrors `tools/check_all.py` plus Dart analysis and tests |
| ADRs 0001 to 0004, risk register (16 risks), threat model v0 | `docs/adr/`, `docs/design/` | Review |

## Checks run at the gate

```
python3 tools/check_all.py
  device profiles: OK (30 devices; 2 excluded as below 5.5 in)
  schemas: OK 12 schemas, 12 valid examples, 11 invalid examples
  contrast vectors: vectors.json matches the reference
  render goldens: OK goldens match the reference
  dependency rules: OK
  app assets: OK
dart analyze --fatal-infos packages/binocula_kit packages/binocula_core packages/features: No issues found
dart format --set-exit-if-changed packages app: 0 changed
dart test in 11 packages: all passed
```

## Defects found and fixed during the phase

- Distance bounds in the profile generator were inverted (minimum feature size is a closest-distance bound, not a farthest one).
- Every phone failed the 20-degree field floor at 40 cm; phone default moved to 35 cm and the floor to 18 degrees (flagged for clinical review, see below).
- The soft-edge indicator in the mask generator produced a filled frame when the soft edge was zero (inverted smoothstep); caught by the first golden run, before any engine code existed.
- The Dart manifest serialised event names in camelCase while the schema uses PascalCase; caught by the generated manifest test.

## Not done in this phase, by design

- No Flutter SDK is available in the build container, so the app and the engine and camera plugins are analysed only in the `flutter` CI job, which has not yet run. Their Dart files contain interfaces and a placeholder `main` only.
- Dart implementations of the ramp, mask generator, hash chain and geometry are Phase 1 work; Phase 0 ships the fixtures they will be tested against and a smoke test that the fixtures exist and parse.
- The week-one spike (zero-copy decode to shader to Flutter texture on a Pixel 6a and an iPhone 12) is the first task of Phase 1 and needs physical devices.

## Items for clinical review before the Core gate

1. Mask coverage 0.25, feature size 3 degrees, rotation 30 s (`therapy_geometry.json`). Estimates from published descriptions, not measured values.
2. Phone viewing distance 35 cm and 18-degree field floor; whether phones should be allowed for therapy at all, or only tablets.
3. Contrast arithmetic on gamma-encoded values (RENDER.md section 2, risk R12).
4. Ramp defaults: start 20 percent, step 5, qualifying 15 minutes, difficulty step-down 5.
5. Luma-only anaglyph (loses colour); acceptability for children versus the crosstalk benefit.

## Decision

Specifications are frozen at: schemas 1.0.0, ramp 1.0.0, render 1.0.0, geometry 1.0.0, Kit 1.0.0. A change to any of them in Phase 1 is a versioned change with regenerated fixtures and a note in this file's successor.
