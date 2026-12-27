# ADR 0004: Specifications are executable references with generated fixtures

Date: 2026-12-27. Status: accepted.

## Context

Two native engines, a Dart core and a clinician portal will each implement the same algorithms: the render pipeline, the contrast ramp, the ledger hash. Prose alone drifts. Shared code is impossible across Swift, Kotlin, Dart and the portal's language.

## Decision

Each algorithm has a prose specification and a small reference implementation in Python under `Specs/` that generates fixtures: golden images for the render pipeline, test vectors for the contrast ramp, a precomputed hash chain for the ledger, device profiles for geometry. Every implementation is tested against the fixtures, never against another implementation. A `--check` mode in each reference fails CI when a fixture is stale, so fixtures change only on purpose, in a reviewable diff, together with the spec text.

## Consequences

- Python and NumPy become a build-time dependency of CI, not of the app.
- A spec change is three things in one commit: prose, reference code, regenerated fixtures.
- The first golden run caught a real defect (an inverted smoothstep at zero soft edge) before any engine code existed; that is the mechanism working as intended.
