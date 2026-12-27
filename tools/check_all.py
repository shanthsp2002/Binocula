#!/usr/bin/env python3
"""Run every specification check in one command (what CI runs, what a developer runs before pushing).

Order:
1. Device profiles are up to date with devices.csv and therapy_geometry.json.
2. Schemas, examples and the ledger hash chain are valid.
3. Contrast ramp vectors match the reference.
4. Render goldens match the reference (slowest; a few seconds).
5. Dependency rules hold across packages.
6. The app's asset copies of the device data equal the files under Specs/.

Each step is its own script so it can be run alone; this file only sequences
them and stops at the first failure. Exit code is that of the failing step.
"""
from __future__ import annotations

import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]

STEPS = [
    ("device profiles", ["python3", "tools/devices/generate_profiles.py", "--check"]),
    ("schemas", ["python3", "tools/schemas/check_schemas.py"]),
    ("contrast vectors", ["python3", "Specs/contrast/ramp_reference.py", "--check"]),
    ("render goldens", ["python3", "Specs/render/render_reference.py", "--check"]),
    ("dependency rules", ["python3", "tools/lint_deps/lint_deps.py"]),
    ("app assets", ["python3", "tools/sync_app_assets.py", "--check"]),
]


def main() -> int:
    """Run the steps in order and return the first non-zero exit code."""
    for name, cmd in STEPS:
        print(f"== {name}")
        result = subprocess.run(cmd, cwd=ROOT, stdin=subprocess.DEVNULL)
        if result.returncode != 0:
            print(f"== {name} FAILED")
            return result.returncode
    print("== all checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
