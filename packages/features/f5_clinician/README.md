# Clinician Link (`f5_clinician`)

Pairs the device with a clinician, receives signed prescriptions, pushes the dose ledger and keeps the audit log.

Status: Dart logic built, tested and integrated with the Core kernel (see `docs/gates/F5.md`). The pinned HTTPS transport, the portal itself and the parent-facing screens arrive with the app shell and the portal project; the external security review is open.

| Field | Value |
|---|---|
| Extension points | capabilityProvider, uiFlow, uiSlotParentSettings, eventPublish, eventSubscribe, dataExport, scheduler |
| Publishes | PrescriptionUpdated (source `clinician`) |
| Subscribes | SessionEnded (sync after each session), AdverseEventReported (sync at once) |
| Stages | none |
| Provides | prescription (the verified clinician prescription), sync |
| Requires | none |
| Network | True, through `PortalTransport` only |
| Camera | False |
| Stores personal data | True (pairing record, consent, verified prescriptions, clinician notes, audit log; the bearer token and device key live in secure storage) |
| Child facing | False |
| Storage schema | 1: key-value records, see `f5_clinician.dart` |

## Modules

| File | What it does |
|---|---|
| `lib/f5_clinician.dart` | Entry point: manifest, pairing, consent, event-driven sync, follow-up reminder, settings status, audit access |
| `lib/src/pairing.dart` | `PairingCode` (Crockford base32 with a check character), `PairingRecord`, `ConsentRecord` |
| `lib/src/transport.dart` | `PortalTransport`: the five calls that may cross the network, their request and response types, failure classes |
| `lib/src/export_types.dart` | `SignedSegment`: a ledger segment with the device's Ed25519 signature |
| `lib/src/device_key.dart` | `DeviceKey` (seed in secure storage), `verifyEd25519` |
| `lib/src/prescriptions.dart` | `ReceivedPrescriptions`: verify against the paired key, store, choose the one in force, provide `prescription` |
| `lib/src/sync.dart` | `SyncEngine`: push segments to the head, summaries when consented, pull prescriptions and notes, exponential backoff, chain-rejected flag |
| `lib/src/audit.dart` | `AuditLog`: append-only record of every pairing, consent, push, pull and refusal |

## Rules it keeps

- **Nothing leaves without consent.** `canSync` is paired and consented on the current wording; revocation stops the next attempt, including the automatic one at session end.
- **Nothing crosses that `transport.dart` does not name.** The app's HTTPS implementation and the security review audit that one file.
- **Only the clinician changes the dose (S7).** A prescription is kept only if it is clinician-signed by the paired key. The Core verifies it a second time, from its own copy of the key, before the therapy gate sees it.
- **The ledger is pushed, never rewritten.** A chain the portal rejects stops sync and raises a flag for both sides; the parent sees it in settings, the clinician in the portal.
- **Every off-device action is audited** and the parent can read the log.

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions in section 6: external security review; threat model update; audit log.
