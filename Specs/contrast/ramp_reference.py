#!/usr/bin/env python3
"""Reference implementation of the fellow-eye contrast ramp (Specs/contrast/RAMP.md).

This file has two jobs:

* ``next_contrast`` is the normative, dependency-free implementation of the daily
  contrast decision. It is written for readability, not speed, and mirrors the
  numbered rules in RAMP.md one for one.
* Run as a script it writes ``vectors.json`` (``--write``) or verifies that the
  stored vectors still match the reference (``--check``, used in CI). The Dart
  Core loads the same vectors in its unit tests, so any divergence between the
  two implementations shows up as a failing test on one side or the other.

Usage:
    python3 Specs/contrast/ramp_reference.py --write
    python3 Specs/contrast/ramp_reference.py --check
"""
from __future__ import annotations

import datetime as dt
import json
import pathlib
import sys
from typing import Any

HERE = pathlib.Path(__file__).resolve().parent
VECTORS = HERE / "vectors.json"
SPEC_VERSION = "1.0.0"


def clamp(value: float, lo: float, hi: float) -> float:
    """Clamp ``value`` into the closed interval [lo, hi]."""
    return min(hi, max(lo, value))


def next_contrast(
    policy: dict[str, Any],
    today: str,
    state: dict[str, Any] | None,
    previous_day: dict[str, Any] | None,
    difficulty_reported: bool,
    clinician_override_percent: float | None,
    policy_changed: bool,
) -> dict[str, Any]:
    """Decide today's fellow-eye contrast.

    Arguments mirror the Inputs table in RAMP.md. ``state`` is the last stored
    ``contrast_state`` (or None), ``previous_day`` is the day summary for the
    calendar day before ``today`` (or None when the child had no sessions that
    day). Returns a ``contrast_state`` dictionary for ``today`` without the
    ``childId`` and ``evaluatedAt`` fields, which the caller adds.

    The rules are evaluated strictly in the order numbered in RAMP.md; the first
    matching rule returns.
    """
    policy_type = policy["type"]
    previous = state["fellowContrastPercent"] if state else None
    observed = (previous_day["attentiveSeconds"] / 60.0) if previous_day else None

    def result(percent: float, reason: str) -> dict[str, Any]:
        """Build the output record with the shared fields filled in."""
        out = {
            "date": today,
            "fellowContrastPercent": percent,
            "previousPercent": previous,
            "policyType": policy_type,
            "reason": reason,
            "qualifyingMinutesObserved": observed,
        }
        return out

    # Rule 1: idempotent within a day.
    if state is not None and state["date"] == today:
        return dict(state)

    # Rule 2: fixed policy.
    if policy_type == "fixed":
        return result(policy["percent"], "fixed")

    lo, hi = policy["minPercent"], policy["maxPercent"]

    # Rule 3: clinician override.
    if clinician_override_percent is not None:
        return result(clamp(clinician_override_percent, lo, hi), "clinicianOverride")

    # Rule 4: first evaluation ever.
    if state is None:
        return result(clamp(policy["startPercent"], lo, hi), "initial")

    current = state["fellowContrastPercent"]

    # Rule 5: the policy changed since the state was computed.
    if policy_changed:
        return result(clamp(current, lo, hi), "policyChanged")

    # Rule 6: a difficulty was reported.
    if difficulty_reported:
        if current <= lo:
            return result(lo, "noChangeAtMin")
        return result(clamp(current - policy["stepDownPercent"], lo, hi), "stepDownDifficulty")

    # Rule 7: nothing happened the previous calendar day.
    if previous_day is None:
        return result(current, "noChangeNoPriorDay")

    # Rule 8: previous day did not reach the qualifying dose.
    if previous_day["attentiveSeconds"] < policy["qualifyingMinutes"] * 60:
        return result(current, "noChangeNotQualified")

    # Rule 9: already at the ceiling.
    if current >= hi:
        return result(hi, "noChangeAtMax")

    # Rule 10: step up.
    return result(clamp(current + policy["stepUpPercent"], lo, hi), "stepUpQualified")


# --------------------------------------------------------------------------- vectors

RAMP = {"type": "ramp", "startPercent": 20, "stepUpPercent": 5, "stepDownPercent": 5,
        "qualifyingMinutes": 15, "minPercent": 10, "maxPercent": 100}
FIXED = {"type": "fixed", "percent": 15}


def st(date: str, pct: float, reason: str = "stepUpQualified") -> dict[str, Any]:
    """Shorthand for a stored contrast state used as a vector input."""
    return {"date": date, "fellowContrastPercent": pct, "previousPercent": None,
            "policyType": "ramp", "reason": reason, "qualifyingMinutesObserved": None}


def day(attentive_seconds: int) -> dict[str, Any]:
    """Shorthand for a previous-day summary used as a vector input."""
    return {"attentiveSeconds": attentive_seconds}


def case(name: str, rule: int, **inputs: Any) -> dict[str, Any]:
    """Build one test vector: named inputs plus the reference's expected output."""
    full = {"policy": RAMP, "today": "2027-01-12", "state": None, "previousDay": None,
            "difficultyReported": False, "clinicianOverridePercent": None, "policyChanged": False}
    full.update(inputs)
    expected = next_contrast(full["policy"], full["today"], full["state"], full["previousDay"],
                             full["difficultyReported"], full["clinicianOverridePercent"], full["policyChanged"])
    return {"name": name, "rule": rule, "input": full, "expected": expected}


def scenario_30_days() -> dict[str, Any]:
    """A month of realistic use: good days, a missed day, a difficulty report, and the ceiling.

    Returns a vector with a list of daily steps so the Dart test can replay the
    whole sequence, feeding each day's output back in as the next day's state.
    """
    start = dt.date(2027, 1, 10)
    # attentive seconds per day; None = no sessions that day
    pattern = [3000, 3600, 500, 3600, None, 3600, 3600, 3600, 3600, 3600, 1200, 3600, 3600, 3600, 3600,
               3600, 3600, 3600, 3600, 3600, 3600, 3600, 3600, 3600, 3600, 3600, 3600, 3600, 3600, 3600]
    difficulty_days = {7}  # a headache reported on day index 7
    override_days = {20: 40.0}  # clinician drops it to 40 on day 20
    steps = []
    state = None
    for i, _ in enumerate(pattern):
        today = (start + dt.timedelta(days=i)).isoformat()
        prev = day(pattern[i - 1]) if i > 0 and pattern[i - 1] is not None else None
        out = next_contrast(RAMP, today, state, prev, i in difficulty_days, override_days.get(i), False)
        steps.append({"today": today, "previousDay": prev, "difficultyReported": i in difficulty_days,
                      "clinicianOverridePercent": override_days.get(i), "expected": out})
        state = out
    return {"name": "scenario_30_days", "rule": 0, "policy": RAMP, "steps": steps}


def build_vectors() -> dict[str, Any]:
    """Assemble every vector: one or more per rule, boundaries, and the 30-day scenario."""
    cases = [
        case("rule1_same_day_is_idempotent", 1, state=st("2027-01-12", 35), previousDay=day(3600)),
        case("rule1_same_day_ignores_difficulty", 1, state=st("2027-01-12", 35), difficultyReported=True),
        case("rule2_fixed_policy", 2, policy=FIXED, state=st("2027-01-11", 35)),
        case("rule2_fixed_policy_first_day", 2, policy=FIXED),
        case("rule3_override_within_bounds", 3, state=st("2027-01-11", 35), clinicianOverridePercent=50),
        case("rule3_override_clamped_high", 3, state=st("2027-01-11", 35), clinicianOverridePercent=150),
        case("rule3_override_clamped_low", 3, state=st("2027-01-11", 35), clinicianOverridePercent=0),
        case("rule3_override_beats_difficulty", 3, state=st("2027-01-11", 35), clinicianOverridePercent=60, difficultyReported=True),
        case("rule3_override_on_first_day", 3, clinicianOverridePercent=30),
        case("rule4_initial", 4),
        case("rule4_initial_start_below_min_is_clamped", 4, policy={**RAMP, "startPercent": 5}),
        case("rule4_initial_start_above_max_is_clamped", 4, policy={**RAMP, "startPercent": 120}),
        case("rule5_policy_changed_keeps_current", 5, state=st("2027-01-11", 35), previousDay=day(3600), policyChanged=True),
        case("rule5_policy_changed_clamps_to_new_bounds", 5, policy={**RAMP, "maxPercent": 30}, state=st("2027-01-11", 35), policyChanged=True),
        case("rule6_difficulty_steps_down", 6, state=st("2027-01-11", 35), previousDay=day(3600), difficultyReported=True),
        case("rule6_difficulty_clamps_at_min", 6, state=st("2027-01-11", 12), difficultyReported=True),
        case("rule6_difficulty_at_min_no_change", 6, state=st("2027-01-11", 10), difficultyReported=True),
        case("rule7_no_previous_day", 7, state=st("2027-01-11", 35)),
        case("rule8_not_qualified_zero", 8, state=st("2027-01-11", 35), previousDay=day(0)),
        case("rule8_not_qualified_one_second_short", 8, state=st("2027-01-11", 35), previousDay=day(899)),
        case("rule9_at_max_stays", 9, state=st("2027-01-11", 100), previousDay=day(3600)),
        case("rule10_step_up_exact_threshold", 10, state=st("2027-01-11", 35), previousDay=day(900)),
        case("rule10_step_up_clamps_at_max", 10, state=st("2027-01-11", 98), previousDay=day(3600)),
        case("rule10_step_up_fractional_values", 10, policy={**RAMP, "stepUpPercent": 2.5}, state=st("2027-01-11", 20), previousDay=day(1000)),
        case("rule10_step_up_after_gap_day_counts_only_previous_calendar_day", 10, state=st("2027-01-09", 35), previousDay=day(3600)),
    ]
    return {"specVersion": SPEC_VERSION, "generatedBy": "Specs/contrast/ramp_reference.py",
            "cases": cases, "scenarios": [scenario_30_days()]}


def main() -> int:
    """Write or check vectors.json; returns the exit code."""
    text = json.dumps(build_vectors(), indent=2) + "\n"
    if "--write" in sys.argv:
        VECTORS.write_text(text)
        data = json.loads(text)
        print(f"wrote {len(data['cases'])} cases and {len(data['scenarios'])} scenarios")
        return 0
    if not VECTORS.exists() or VECTORS.read_text() != text:
        print("vectors.json is stale or missing; run with --write", file=sys.stderr)
        return 1
    print("vectors.json matches the reference")
    return 0


if __name__ == "__main__":
    sys.exit(main())
