#!/usr/bin/env python3
"""Validate the Binocula JSON Schemas and their example instances.

What this script does
---------------------
1. Loads every ``*.schema.json`` in ``Specs/schemas`` into one registry so that
   relative ``$ref`` links between files (for example
   ``common.schema.json#/$defs/uuid``) resolve.
2. Checks that each schema is itself a valid JSON Schema 2020-12 document.
3. Validates every example in ``Specs/schemas/examples/valid/<schema>/*.json``
   against its schema and fails if any is rejected.
4. Validates every example in ``Specs/schemas/examples/invalid/<schema>/*.json``
   and fails if any is *accepted* (these guard against schemas that are too loose).
5. Recomputes the hash chain in ``examples/ledger_chain.json`` using the rule in
   ``LEDGER_HASHING.md`` and fails if any stored hash differs. With
   ``--write-chain`` it rewrites the stored hashes instead (use after editing
   the example rows).

Usage
-----
    python3 tools/schemas/check_schemas.py            # CI mode: exit 1 on any failure
    python3 tools/schemas/check_schemas.py --write-chain

Dependencies: ``jsonschema`` (``pip install jsonschema``). Standard library otherwise.
"""
from __future__ import annotations

import hashlib
import json
import pathlib
import sys

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCHEMA_DIR = ROOT / "Specs" / "schemas"
EXAMPLES = SCHEMA_DIR / "examples"
CHAIN_FILE = EXAMPLES / "ledger_chain.json"
GENESIS_PREFIX = "binocula-ledger-genesis:"


def load_schemas() -> tuple[dict[str, dict], Registry]:
    """Read every schema file and build a registry keyed by each schema's ``$id``.

    Returns a mapping from schema file stem (for example ``prescription``) to the
    parsed schema, plus the registry needed by the validator to follow ``$ref``.
    """
    schemas: dict[str, dict] = {}
    registry = Registry()
    for path in sorted(SCHEMA_DIR.glob("*.schema.json")):
        schema = json.loads(path.read_text())
        stem = path.name.replace(".schema.json", "")
        schemas[stem] = schema
        registry = registry.with_resource(schema["$id"], Resource.from_contents(schema))
    return schemas, registry


def canonical_json(value) -> str:
    """Serialise a JSON value per RFC 8785 as far as this project needs.

    Keys are sorted, there is no whitespace, and integers are written without a
    decimal point. Floats are written in Python's shortest round-trip form, which
    matches RFC 8785 for the values used in this project (no exponents appear in
    Binocula payloads). Dart's implementation must agree on every example.
    """
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def event_hash(prev_hash: str, row: dict) -> str:
    """Compute the SHA-256 hash of one ledger row per LEDGER_HASHING.md.

    ``row`` holds ``seq``, ``sessionId`` (string or None), ``tsMono``, ``type``
    and ``payload``. ``tsWall`` is intentionally excluded from the hash.
    """
    session = row["sessionId"] if row["sessionId"] is not None else "null"
    material = "\n".join([
        prev_hash,
        str(row["seq"]),
        session,
        str(row["tsMono"]),
        row["type"],
        canonical_json(row["payload"]),
    ])
    return hashlib.sha256(material.encode("utf-8")).hexdigest()


def genesis_hash(install_key_fingerprint: str) -> str:
    """Return the ``prevHash`` of the first ledger row for an installation."""
    return hashlib.sha256((GENESIS_PREFIX + install_key_fingerprint).encode("utf-8")).hexdigest()


def check_chain(write: bool) -> list[str]:
    """Verify (or with ``write`` rewrite) the example hash chain.

    Returns a list of human-readable problems; empty means the chain is consistent.
    """
    problems: list[str] = []
    chain = json.loads(CHAIN_FILE.read_text())
    prev = genesis_hash(chain["installKeyFingerprint"])
    chain["genesisHash"] = prev
    for row in chain["rows"]:
        expected_prev = prev
        computed = event_hash(expected_prev, row)
        if write:
            row["prevHash"], row["hash"] = expected_prev, computed
        else:
            if row["prevHash"] != expected_prev:
                problems.append(f"ledger_chain seq {row['seq']}: prevHash mismatch")
            if row["hash"] != computed:
                problems.append(f"ledger_chain seq {row['seq']}: hash mismatch (expected {computed})")
        prev = computed
    if write:
        CHAIN_FILE.write_text(json.dumps(chain, indent=2) + "\n")
    return problems


def main() -> int:
    """Run every check and return the process exit code (0 = all good)."""
    write_chain = "--write-chain" in sys.argv
    schemas, registry = load_schemas()
    problems: list[str] = []

    # 1. Each schema must be a valid 2020-12 schema.
    for name, schema in schemas.items():
        try:
            Draft202012Validator.check_schema(schema)
        except Exception as exc:  # noqa: BLE001 - report every schema problem
            problems.append(f"{name}: invalid schema: {exc}")

    validators = {
        name: Draft202012Validator(schema, registry=registry) for name, schema in schemas.items()
    }

    # 2. Valid examples must pass.
    for schema_dir in sorted((EXAMPLES / "valid").iterdir()):
        validator = validators.get(schema_dir.name)
        if validator is None:
            problems.append(f"examples/valid/{schema_dir.name}: no such schema")
            continue
        for example in sorted(schema_dir.glob("*.json")):
            errors = sorted(validator.iter_errors(json.loads(example.read_text())), key=lambda e: list(e.path))
            for err in errors:
                problems.append(f"{example.relative_to(SCHEMA_DIR)}: {'/'.join(map(str, err.path)) or '<root>'}: {err.message}")

    # 3. Invalid examples must fail.
    for schema_dir in sorted((EXAMPLES / "invalid").iterdir()):
        validator = validators.get(schema_dir.name)
        if validator is None:
            problems.append(f"examples/invalid/{schema_dir.name}: no such schema")
            continue
        for example in sorted(schema_dir.glob("*.json")):
            if validator.is_valid(json.loads(example.read_text())):
                problems.append(f"{example.relative_to(SCHEMA_DIR)}: was accepted but should be rejected")

    # 4. Hash chain consistency (with --write-chain this fills in the hashes first).
    problems.extend(check_chain(write_chain))

    # 5. Every ledger_chain row must also be a valid ledger_event.
    chain = json.loads(CHAIN_FILE.read_text())
    for row in chain["rows"]:
        for err in validators["ledger_event"].iter_errors(row):
            problems.append(f"ledger_chain seq {row['seq']}: {err.message}")

    for p in problems:
        print("FAIL", p)
    counts = {
        "schemas": len(schemas),
        "valid examples": sum(1 for _ in (EXAMPLES / "valid").rglob("*.json")),
        "invalid examples": sum(1 for _ in (EXAMPLES / "invalid").rglob("*.json")),
    }
    print(("OK " if not problems else "FAILED ") + ", ".join(f"{v} {k}" for k, v in counts.items()))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
