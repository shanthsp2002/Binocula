#!/usr/bin/env python3
"""Enforce the dependency rules of the Binocula architecture (design section 4.1).

Rules checked, each by scanning Dart source and pubspec files:

1. Feature packages (``packages/features/*``) may import only ``package:binocula_kit``,
   ``dart:*`` core libraries, and third-party packages listed in their own pubspec.
   They may never import ``binocula_core``, another feature, the engine or
   camera plugins, or Flutter directly in Phase 0 (UI builders arrive via the Kit).
2. ``binocula_kit`` imports nothing from the repository (it is the leaf contract).
3. ``binocula_core`` never imports a feature package.
4. Network: a feature whose ``manifest.json`` has ``declaresNetwork: false`` may
   not import ``package:http``, ``dart:io`` sockets or ``HttpClient``.
5. Platform channels (``MethodChannel``, ``EventChannel``) appear only under
   ``packages/binocula_engine`` and ``packages/binocula_camera``.
6. Every feature has a ``manifest.json`` that validates against the schema
   (delegated to ``tools/schemas/check_schemas.py`` conventions: same validator).

Exit code 1 and a list of violations on failure. CI runs this on every pull request.
"""
from __future__ import annotations

import json
import pathlib
import re
import sys

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

ROOT = pathlib.Path(__file__).resolve().parents[2]
PACKAGES = ROOT / "packages"
FEATURES = PACKAGES / "features"
SCHEMAS = ROOT / "Specs" / "schemas"

IMPORT_RE = re.compile(r"""^\s*(?:import|export)\s+['"]([^'"]+)['"]""", re.MULTILINE)
CHANNEL_RE = re.compile(r"\b(MethodChannel|EventChannel|BasicMessageChannel)\b")
NETWORK_RE = re.compile(r"package:http/|HttpClient|Socket\b|package:dio/|package:web_socket")


def dart_files(root: pathlib.Path):
    """Yield every .dart file under root, skipping generated and tool folders."""
    for path in root.rglob("*.dart"):
        if ".dart_tool" in path.parts or "build" in path.parts:
            continue
        yield path


def imports_of(path: pathlib.Path) -> list[str]:
    """Return the import and export targets of a Dart file."""
    return IMPORT_RE.findall(path.read_text(errors="replace"))


def declared_deps(pubspec: pathlib.Path, *, dev: bool = False) -> set[str]:
    """Package names listed under dependencies: in a pubspec (cheap YAML scan).

    With ``dev=True`` the dev_dependencies: section is included; test files
    may use those, library files may not.
    """
    deps: set[str] = set()
    section = None
    wanted = {"dependencies", "dev_dependencies"} if dev else {"dependencies"}
    for line in pubspec.read_text().splitlines():
        if re.match(r"^(dependencies|dev_dependencies|dependency_overrides):", line):
            section = line.split(":")[0]
            continue
        if re.match(r"^\S", line):
            section = None
        if section in wanted:
            m = re.match(r"^  ([a-z_][a-z0-9_]*):", line)
            if m:
                deps.add(m.group(1))
    return deps


def manifest_validator() -> Draft202012Validator:
    """Validator for feature_manifest.schema.json with cross-file refs resolved."""
    registry = Registry()
    for p in SCHEMAS.glob("*.schema.json"):
        s = json.loads(p.read_text())
        registry = registry.with_resource(s["$id"], Resource.from_contents(s))
    schema = json.loads((SCHEMAS / "feature_manifest.schema.json").read_text())
    return Draft202012Validator(schema, registry=registry)


def check_features(problems: list[str]) -> None:
    """Rules 1, 4 and 6 for every feature package."""
    validator = manifest_validator()
    if not FEATURES.exists():
        return
    for pkg in sorted(p for p in FEATURES.iterdir() if p.is_dir()):
        manifest_path = pkg / "manifest.json"
        if not manifest_path.exists():
            problems.append(f"{pkg.name}: missing manifest.json")
            continue
        manifest = json.loads(manifest_path.read_text())
        for err in validator.iter_errors(manifest):
            problems.append(f"{pkg.name}/manifest.json: {'/'.join(map(str, err.path)) or '<root>'}: {err.message}")
        if manifest.get("id") != pkg.name:
            problems.append(f"{pkg.name}: manifest id {manifest.get('id')!r} does not match directory")
        allowed = declared_deps(pkg / "pubspec.yaml") | {"binocula_kit", pkg.name}
        allowed_in_tests = declared_deps(pkg / "pubspec.yaml", dev=True) | allowed
        for path in dart_files(pkg):
            in_tests = (pkg / "test") in path.parents
            for target in imports_of(path):
                rel = path.relative_to(ROOT)
                if target.startswith("package:"):
                    name = target[len("package:"):].split("/")[0]
                    if name in ("binocula_core", "binocula_engine", "binocula_camera", "flutter"):
                        problems.append(f"{rel}: feature imports forbidden package {name}")
                    elif name.startswith("f") and (FEATURES / name).exists() and name != pkg.name:
                        problems.append(f"{rel}: feature imports another feature {name}")
                    elif name not in (allowed_in_tests if in_tests else allowed):
                        where = "dependencies or dev_dependencies" if in_tests else "dependencies"
                        problems.append(f"{rel}: imports {name} which is not in pubspec {where}")
            if not manifest.get("declaresNetwork", False):
                text = path.read_text(errors="replace")
                if NETWORK_RE.search(text):
                    problems.append(f"{path.relative_to(ROOT)}: network use without declaresNetwork")


def check_kit_and_core(problems: list[str]) -> None:
    """Rules 2 and 3."""
    for path in dart_files(PACKAGES / "binocula_kit"):
        for target in imports_of(path):
            if target.startswith("package:") and not target.startswith("package:binocula_kit/"):
                name = target[len("package:"):].split("/")[0]
                if name in ("binocula_core", "binocula_engine", "binocula_camera") or (FEATURES / name).exists():
                    problems.append(f"{path.relative_to(ROOT)}: kit imports repository package {name}")
    for path in dart_files(PACKAGES / "binocula_core"):
        for target in imports_of(path):
            if target.startswith("package:"):
                name = target[len("package:"):].split("/")[0]
                if (FEATURES / name).exists():
                    problems.append(f"{path.relative_to(ROOT)}: core imports feature {name}")


def check_channels(problems: list[str]) -> None:
    """Rule 5: platform channels only in the engine and camera plugins."""
    allowed_roots = (PACKAGES / "binocula_engine", PACKAGES / "binocula_camera")
    for path in dart_files(ROOT):
        if any(path.is_relative_to(a) for a in allowed_roots):
            continue
        if "test" in path.parts:
            continue
        if CHANNEL_RE.search(path.read_text(errors="replace")):
            problems.append(f"{path.relative_to(ROOT)}: platform channel outside engine or camera plugin")


def main() -> int:
    """Run all rules; print violations; return the exit code."""
    problems: list[str] = []
    check_features(problems)
    check_kit_and_core(problems)
    check_channels(problems)
    for p in problems:
        print("FAIL", p)
    print("OK dependency rules hold" if not problems else f"FAILED {len(problems)} violations")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
