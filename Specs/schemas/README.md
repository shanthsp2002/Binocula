# Binocula schemas

JSON Schema (draft 2020-12) for every type the Core persists or exchanges with features, engines and the clinician portal. These files are the contract: the Dart models, the SQLite tables, the native engine parameter structs and the portal API are all generated from or tested against them.

JSON cannot carry comments, so every schema and every field has a `description`. Read those as the developer documentation for the type.

## Files

| Schema | What it describes | Owner module |
|---|---|---|
| `common.schema.json` | Shared primitives: UUID, timestamps, eye, percent, fraction, degrees, semver, hashes, display mode, matrices, normalised points | Kit |
| `child_profile.schema.json` | The minimal child record (nickname, avatar, birth month and year, amblyopic eye). No identity fields by design | Core Store |
| `prescription.schema.json` | Dose, block lengths, contrast policy (ramp or fixed), mask policy, optional fixation blur, follow-ups, clinician lock and signature | Core Therapy Engine; written by F5 or the parent gate |
| `contrast_state.schema.json` | The fellow-eye contrast in force for one day and the reason it was chosen | Core Therapy Engine |
| `session.schema.json` | Index row for one therapy block; durations are derived from the ledger, not stored here | Core Therapy Engine |
| `events.schema.json` | Payload of every Kit v1 event (18 types) | Kit |
| `ledger_event.schema.json` | Envelope for one append-only ledger row: seq, clocks, type, payload, hash chain | Core Dose Ledger |
| `daily_summary.schema.json` | Materialised per-day totals recomputed from ledger events | Core Dose Ledger |
| `safety_pause.schema.json` | A hold on therapy raised by parent, clinician or system | Core Therapy Engine |
| `device_geometry.schema.json` | The screen geometry in force on this installation (known profile or computed and confirmed) | Core Geometry |
| `feature_manifest.schema.json` | What a plug-in declares about itself: extension points, events, capabilities, network and camera use | Kit / Kernel |
| `engine_params.schema.json` | The full parameter set the Core hands to a native Dichoptic Engine each frame | Core to engines |

Supporting documents:

- `LEDGER_HASHING.md`: the exact byte layout and hash rule for the ledger chain, with a worked example in `examples/ledger_chain.json`.
- `examples/valid/<schema>/*.json`: instances that must validate. They double as fixtures for Dart tests.
- `examples/invalid/<schema>/*.json`: instances that must be rejected. They guard against schemas drifting loose.

## Checking

```bash
python3 tools/schemas/check_schemas.py
```

Validates each schema, every valid and invalid example, and the hash chain. CI runs this on every pull request. After editing the rows of `examples/ledger_chain.json`, run with `--write-chain` to recompute the stored hashes, then commit.

## Rules for changing a schema

1. Adding an optional field or a new event type: minor Kit version. Add a valid example that uses it.
2. Removing or renaming a field, changing a type, or making a field required: major Kit version. Update every example and the Dart models in the same change.
3. Never widen `additionalProperties`. Unknown fields are rejected on purpose so that typos and undeclared data cannot reach the ledger.
4. Sensitive data has no home here. If a feature needs to store more about the child than `child_profile` holds, it sets `storesPersonalData` in its manifest and keeps the data in its own namespace with its own schema and privacy review.
