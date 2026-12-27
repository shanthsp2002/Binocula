#!/usr/bin/env python3
"""Copy the data files the app needs at runtime from Specs/ into the app's asset folder.

The app reads `display_profiles.json` and `therapy_geometry.json` as Flutter
assets. The authoritative copies live under `Specs/devices/` so that the
generator, CI and documentation all point at one place; this script keeps the
app's copies identical.

Usage:
    python3 tools/sync_app_assets.py          # copy
    python3 tools/sync_app_assets.py --check  # fail if the copies differ (CI)
"""
from __future__ import annotations

import filecmp
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCES = [ROOT / "Specs" / "devices" / "display_profiles.json",
           ROOT / "Specs" / "devices" / "therapy_geometry.json"]
DEST = ROOT / "app" / "binocula" / "assets" / "specs"


def main() -> int:
    """Copy or check; returns the exit code."""
    DEST.mkdir(parents=True, exist_ok=True)
    stale = [s.name for s in SOURCES
             if not (DEST / s.name).exists() or not filecmp.cmp(s, DEST / s.name, shallow=False)]
    if "--check" in sys.argv:
        for name in stale:
            print(f"FAIL app asset {name} differs from Specs/devices; run tools/sync_app_assets.py")
        print("OK app assets match Specs" if not stale else f"FAILED {len(stale)} stale assets")
        return 1 if stale else 0
    for s in SOURCES:
        shutil.copyfile(s, DEST / s.name)
        print(f"copied {s.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
