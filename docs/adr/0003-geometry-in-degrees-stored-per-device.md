# ADR 0003: Therapy parameters in degrees, device numbers stored as data

Date: 2026-12-27. Status: accepted.

## Context

The same therapy must look the same on a 5.5-inch phone at 35 cm and a 12.9-inch tablet at 50 cm. Android devices report pixel density unreliably. Screen-size assumptions buried in code are the kind of bug that surfaces months later on a device nobody tested.

## Decision

Every therapy parameter (mask size and coverage, blur radius, field-of-view limits, viewing distances, luminance band) is specified in degrees of visual angle, centimetres and nits in `Specs/devices/therapy_geometry.json`. Every known device has a generated profile in `display_profiles.json` with its pixels per degree, allowed distance range, mask and blur pixel sizes and brightness fraction, produced by `tools/devices/generate_profiles.py` from `devices.csv`. CI fails on a stale table. Unknown devices get a computed profile that feature F1 must confirm with a physical-size check. A profile can refuse therapy, with reasons, when no viewing distance satisfies the constraints.

## Consequences

- No pixel constant for therapy exists in code; the Dart geometry module must reproduce the generator's numbers in a unit test.
- Changing a clinical constant is a data change plus a regenerated table, reviewable in a diff.
- The first run of the numbers already changed two decisions: phone default distance moved from 40 to 35 cm and the field floor from 20 to 18 degrees; the sub-5.5-inch iPhones are excluded from therapy mode.
