#!/usr/bin/env python3
"""Create a new feature package that follows the Kit contract.

A feature is a pure-Dart package under ``packages/features/<id>`` that depends
on ``binocula_kit`` only. This generator writes:

* ``pubspec.yaml`` with the workspace resolution and the kit dependency,
* ``manifest.json`` validating against ``Specs/schemas/feature_manifest.schema.json``,
* ``lib/<id>.dart`` with a documented ``Feature`` stub whose manifest mirrors the JSON,
* ``test/<id>_manifest_test.dart`` checking the Dart manifest and the JSON agree,
* ``README.md`` describing the feature's purpose and gate.

Usage:
    python3 tools/scaffold/new_feature.py f10_example "Example Feature" "One sentence of purpose." \
        --points eventSubscribe,uiSlotHome --subscribes SessionEnded --child-facing

After generating, add the package to the ``workspace`` list in the root
``pubspec.yaml`` and run ``dart pub get``.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
FEATURES = ROOT / "packages" / "features"


def pascal(ident: str) -> str:
    """``f4_gaze`` -> ``F4Gaze``: the Dart class name for a feature id."""
    return "".join(part.capitalize() for part in ident.split("_"))


def dart_set(enum_name: str, values: list[str]) -> str:
    """Render a Dart set literal of enum members, or an empty const set."""
    if not values:
        return f"const <{enum_name}>{{}}"
    return "{" + ", ".join(f"{enum_name}.{camel(v)}" for v in values) + "}"


def camel(schema_name: str) -> str:
    """``SessionEnded`` -> ``sessionEnded``; identifiers already camelCase pass through."""
    return schema_name[0].lower() + schema_name[1:]


def write(path: pathlib.Path, text: str, force: bool) -> None:
    """Write ``text`` to ``path`` unless it exists and ``force`` is false."""
    if path.exists() and not force:
        print(f"skip (exists) {path.relative_to(ROOT)}")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    print(f"wrote {path.relative_to(ROOT)}")


def generate(args: argparse.Namespace) -> None:
    """Generate every file for the feature described by ``args``."""
    fid = args.id
    if not re.fullmatch(r"[a-z][a-z0-9_]{1,40}", fid):
        sys.exit("feature id must match ^[a-z][a-z0-9_]{1,40}$")
    pkg = FEATURES / fid
    cls = pascal(fid)
    points = [p for p in args.points.split(",") if p]
    publishes = [p for p in args.publishes.split(",") if p]
    subscribes = [p for p in args.subscribes.split(",") if p]
    stages = [p for p in args.stages.split(",") if p]
    provided = [p for p in args.provides.split(",") if p]
    required = [p for p in args.requires.split(",") if p]

    manifest = {
        "id": fid, "version": "0.1.0", "kitRange": "^1.0.0", "displayName": args.name,
        "description": args.purpose, "extensionPoints": points, "publishes": publishes,
        "subscribes": subscribes, "stages": stages, "capabilitiesProvided": provided,
        "capabilitiesRequired": required, "declaresNetwork": args.network,
        "declaresCamera": args.camera, "storesPersonalData": args.personal_data,
        "childFacing": args.child_facing, "storageNamespace": f"f_{fid}", "schemaVersion": 0,
    }

    write(pkg / "pubspec.yaml", f"""# {fid}: {args.name}.
#
# A Binocula feature package. Depends on binocula_kit only (enforced by
# tools/lint_deps). See README.md for purpose and gate, and
# Specs/kit/KIT-1.0.md for the contract this package follows.
name: {fid}
description: {args.name} feature for Binocula.
version: 0.1.0
publish_to: none
resolution: workspace

environment:
  sdk: ^3.6.0

dependencies:
  binocula_kit: ^1.0.0

dev_dependencies:
  lints: ^5.0.0
  test: ^1.25.0
""", args.force)

    write(pkg / "manifest.json", json.dumps(manifest, indent=2) + "\n", args.force)

    write(pkg / "lib" / f"{fid}.dart", f'''/// {args.name} ({fid}).
///
/// {args.purpose}
///
/// This is the Phase 0 stub: the manifest is complete and validated, and the
/// lifecycle methods are documented no-ops. The feature's own phase fills in
/// [register] and its storage; see README.md for scope and exit gate.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Entry point of the {args.name} feature.
final class {cls}Feature implements Feature {{
  /// Creates the feature. Features are constructed by the app's composition
  /// root and must not do work in the constructor.
  {cls}Feature();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: '{fid}',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: '{args.name}',
        description: '{args.purpose.replace("'", "\\'")}',
        extensionPoints: {dart_set("ExtensionPoint", points)},
        publishes: {dart_set("EventType", publishes)},
        subscribes: {dart_set("EventType", subscribes)},
        stages: {dart_set("StageId", stages)},
        capabilitiesProvided: {dart_set("Capability", provided)},
        capabilitiesRequired: {dart_set("Capability", required)},
        declaresNetwork: {str(args.network).lower()},
        declaresCamera: {str(args.camera).lower()},
        storesPersonalData: {str(args.personal_data).lower()},
        childFacing: {str(args.child_facing).lower()},
        schemaVersion: 0,
      );

  @override
  Future<void> migrate(int? from, FeatureStore store) async {{
    // Phase 0: no storage yet. Each later schema version adds its migration
    // here, guarded by `from`, and must stay idempotent.
  }}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {{
    // Phase 0: nothing attached. Only extension points declared in the
    // manifest may be used here; the Kernel enforces it.
  }}

  @override
  Future<void> dispose() async {{
    // Phase 0: nothing to release.
  }}
}}
''', args.force)

    write(pkg / "test" / f"{fid}_manifest_test.dart", f'''/// Checks that the Dart manifest of {fid} and its manifest.json agree.
///
/// manifest.json is what the schema validator and the dependency lint read;
/// the Dart manifest is what the Kernel reads at runtime. They must be the
/// same document, so this test compares them field by field.
library;

import 'dart:convert';
import 'dart:io';

import 'package:{fid}/{fid}.dart';
import 'package:test/test.dart';

/// Finds this package's manifest.json whether tests run from the package or
/// from the workspace root.
File manifestFile() {{
  for (final candidate in ['manifest.json', 'packages/features/{fid}/manifest.json']) {{
    final f = File(candidate);
    if (f.existsSync()) return f;
  }}
  throw StateError('manifest.json not found from ${{Directory.current.path}}');
}}

void main() {{
  test('Dart manifest equals manifest.json', () {{
    final json = jsonDecode(manifestFile().readAsStringSync()) as Map<String, Object?>;
    final dart = {cls}Feature().manifest.toJson();
    for (final key in json.keys) {{
      final a = json[key];
      final b = dart[key];
      if (a is List && b is List) {{
        expect(b.toSet(), a.toSet(), reason: key);
      }} else {{
        expect(b, a, reason: key);
      }}
    }}
    expect(dart.keys.toSet(), json.keys.toSet());
  }});
}}
''', args.force)

    write(pkg / "README.md", f"""# {args.name} (`{fid}`)

{args.purpose}

Status: Phase 0 stub. Manifest complete; behaviour arrives in this feature's own phase.

| Field | Value |
|---|---|
| Extension points | {", ".join(points) or "none"} |
| Publishes | {", ".join(publishes) or "none"} |
| Subscribes | {", ".join(subscribes) or "none"} |
| Stages | {", ".join(stages) or "none"} |
| Provides | {", ".join(provided) or "none"} |
| Requires | {", ".join(required) or "none"} |
| Network | {args.network} |
| Camera | {args.camera} |
| Stores personal data | {args.personal_data} |
| Child facing | {args.child_facing} |

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions listed for this feature in section 6.
""", args.force)


def format_dart(pkg: pathlib.Path) -> None:
    """Run `dart format` on the generated package if the Dart SDK is on PATH.

    The generator writes readable but not canonically formatted Dart; CI runs
    `dart format --set-exit-if-changed`, so formatting here keeps a freshly
    scaffolded feature green without a manual step.
    """
    import shutil
    import subprocess
    if shutil.which("dart") is None:
        print("dart not on PATH; run `dart format` on the new package before committing")
        return
    subprocess.run(["dart", "format", str(pkg)], check=False, stdin=subprocess.DEVNULL)


def main() -> None:
    """Parse arguments and generate."""
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("id")
    p.add_argument("name")
    p.add_argument("purpose")
    p.add_argument("--points", default="", help="comma-separated extension points")
    p.add_argument("--publishes", default="", help="comma-separated event schema names")
    p.add_argument("--subscribes", default="", help="comma-separated event schema names")
    p.add_argument("--stages", default="")
    p.add_argument("--provides", default="", help="comma-separated capabilities")
    p.add_argument("--requires", default="", help="comma-separated capabilities")
    p.add_argument("--network", action="store_true")
    p.add_argument("--camera", action="store_true")
    p.add_argument("--personal-data", action="store_true")
    p.add_argument("--child-facing", action="store_true")
    p.add_argument("--force", action="store_true", help="overwrite existing files")
    args = p.parse_args()
    generate(args)
    format_dart(FEATURES / args.id)


if __name__ == "__main__":
    main()
