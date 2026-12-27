# Fellow-eye contrast ramp specification

Version 1.0.0. Implements requirement D3 and the `contrastPolicy` field of `prescription.schema.json`.

## Purpose

Dichoptic therapy shows the amblyopic eye the picture at full contrast and the fellow (strong) eye a reduced-contrast picture. As the child's binocular function improves, the fellow-eye contrast is raised so the two eyes are asked to work together under less and less handicap. This document defines, as a pure function with test vectors, exactly how that contrast is chosen each day, so the Dart Core, the clinician portal and any analysis script agree to the last percentage point.

The default rule follows the PEDIG Dig Rush protocol adapted to passive video: contrast changes at most once per day, only after a day with enough attentive viewing, in small steps, and it steps down after a reported difficulty. A `fixed` policy is also supported because Luminopia One appears to use a constant level. Which policy is clinically better is not settled; it is a clinician setting, and every decision is logged so a future study can compare.

## Inputs

| Name | Type | Meaning |
|---|---|---|
| `policy` | `prescription.contrastPolicy` | `ramp` with `startPercent`, `stepUpPercent`, `stepDownPercent`, `qualifyingMinutes`, `minPercent`, `maxPercent`; or `fixed` with `percent` |
| `today` | date | Local calendar date of the evaluation |
| `state` | `contrast_state` or null | The most recent stored state, if any |
| `previousDay` | day summary or null | Attentive seconds for the calendar day immediately before `today`; null if no sessions that day |
| `difficultyReported` | boolean | True if a parent or clinician reported difficulty since the last evaluation |
| `clinicianOverridePercent` | number or null | A one-off contrast set by the clinician for today |
| `policyChanged` | boolean | True if the policy differs from the one `state` was computed under (the caller compares a policy fingerprint) |

## Output

A `contrast_state` for `today` with `fellowContrastPercent`, `previousPercent`, `policyType`, `reason` and `qualifyingMinutesObserved`.

## Algorithm

Evaluate in this order; the first rule that applies decides.

1. **Same day.** If `state` exists and `state.date == today`, return `state` unchanged. The function is idempotent within a day; the second session of a day never moves the contrast.
2. **Fixed policy.** If `policy.type == fixed`, return `policy.percent` with reason `fixed`.
3. **Clinician override.** If `clinicianOverridePercent` is not null, return `clamp(override)` with reason `clinicianOverride`.
4. **No prior state.** If `state` is null, return `clamp(startPercent)` with reason `initial`.
5. **Policy changed.** If `policyChanged`, return `clamp(state.fellowContrastPercent)` with reason `policyChanged`. No step is taken on the day the policy changes.
6. **Difficulty.** If `difficultyReported`: if `state.percent <= minPercent` return `minPercent` with `noChangeAtMin`; else return `clamp(state.percent - stepDownPercent)` with `stepDownDifficulty`.
7. **No previous day.** If `previousDay` is null, return `state.percent` with `noChangeNoPriorDay`.
8. **Not qualified.** If `previousDay.attentiveSeconds < qualifyingMinutes * 60`, return `state.percent` with `noChangeNotQualified`.
9. **At maximum.** If `state.percent >= maxPercent`, return `maxPercent` with `noChangeAtMax`.
10. **Step up.** Return `clamp(state.percent + stepUpPercent)` with `stepUpQualified`.

`clamp(x) = min(maxPercent, max(minPercent, x))`. Percentages are decimal numbers; implementations must not round. `previousPercent` is `state.fellowContrastPercent` when `state` exists, else null. `qualifyingMinutesObserved` is `previousDay.attentiveSeconds / 60` when `previousDay` exists, else null.

Rules 4 and 5 apply the clamp so that a prescription whose `startPercent` lies outside `[min, max]`, or a policy change that moves the bounds, never leaves an out-of-range value in force.

## Decision table

| state | policy | override | changed | difficulty | previousDay | result |
|---|---|---|---|---|---|---|
| same date | any | any | any | any | any | unchanged |
| any | fixed | any | any | any | any | fixed percent, `fixed` |
| any | ramp | set | any | any | any | clamp(override), `clinicianOverride` |
| null | ramp | null | any | any | any | clamp(start), `initial` |
| exists | ramp | null | true | any | any | clamp(current), `policyChanged` |
| exists | ramp | null | false | true | any | current - stepDown clamped, `stepDownDifficulty` or `noChangeAtMin` |
| exists | ramp | null | false | false | null | current, `noChangeNoPriorDay` |
| exists | ramp | null | false | false | < qualifying | current, `noChangeNotQualified` |
| exists | ramp | null | false | false | >= qualifying, at max | max, `noChangeAtMax` |
| exists | ramp | null | false | false | >= qualifying | current + stepUp clamped, `stepUpQualified` |

## What is deliberately not in the rule

- **Performance signals.** Passive video gives no per-trial correctness, so "success" is dose, not score. Feature F9 (games) may add a performance-based policy as a new `contrastPolicy.type` in a later Kit version.
- **Time of day or session count.** Only the calendar day matters.
- **Catch-up.** Missing a day never moves the contrast down; only a reported difficulty or a clinician does.

## Files

- `ramp_reference.py`: the reference implementation in plain Python and the generator for `vectors.json`.
- `vectors.json`: input and expected output for every rule, every boundary and a 30-day scenario. The Dart implementation must pass all of them (`packages/binocula_core/test/contrast_ramp_vectors_test.dart`).
- Run `python3 Specs/contrast/ramp_reference.py --check` to verify that `vectors.json` matches the reference; CI does this.
