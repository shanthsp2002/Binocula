# Threat model

Version 1 (updated at the F5 gate). Updated at every gate. Scope: the app on the family's device, its local data, and the boundaries to features, engines, the camera and, later, the clinician portal.

## Assets

| Asset | Why it matters |
|---|---|
| Child profile (nickname, avatar, birth month and year, amblyopic eye) | Personal data of a child, even though minimal |
| Dose ledger and daily summaries | Clinical record; must be accurate and tamper-evident |
| Prescription | Changing it changes the therapy delivered |
| Adverse-event reports and safety pauses | Safety record |
| Camera stream (F4) | Images of a child; must never be stored or transmitted |
| Pairing code and sync keys (F5) | Link to the clinician's identity record |
| Parent PIN and biometrics binding | Gate to everything above |

## Trust boundaries

1. **Child to app.** The child is a user who must not reach settings, prescriptions or exports. Control: parent gate on every non-therapy screen.
2. **Feature to Core.** Features are in-process but untrusted by design. Controls: manifest-declared extension points enforced by the Kernel, no ledger writes, namespaced storage, no network without declaration, lint in CI.
3. **Dart to native engine and camera.** Controls: narrow method channels; camera API returns numbers only; engine receives parameters and textures only.
4. **Device to outside.** Phase 1 has no network at all. F5 adds TLS 1.3 with pinning, signed prescriptions, signed ledger segments, revocable consent.
5. **Device at rest.** Controls: SQLCipher database with a hardware-backed key; ledger chain head in secure storage; no logs with personal data.

## Threats and controls (STRIDE, Phase 0 scope)

| Threat | Example | Control |
|---|---|---|
| Spoofing | A sibling pretends to be the parent to change the dose | PIN with lockout; biometrics bound to the device owner |
| Tampering | Editing the SQLite file to inflate adherence | Hash chain with head in secure storage; portal verifies chain |
| Repudiation | Dispute over whether sessions happened | Monotonic clock plus wall clock per event; chain ordering |
| Information disclosure | Backup or file manager exposes the database | Encryption at rest; no plaintext exports without the gate; camera frames never written |
| Denial of service | A feature loops and freezes the session | Watchdog cancellation; feature isolation; render thread free of feature code |
| Elevation of privilege | A feature calls an undeclared extension point | Kernel validation at register; lint in CI; undeclared use disables the feature |

## Added at the F5 gate: the device to the clinic

| Threat | Example | Control |
|---|---|---|
| Spoofing the clinician | A forged or replayed prescription raises the dose | Ed25519 signature over canonical JSON, verified by F5 against the key paired with and again by the Core `PrescriptionIntake`; unsigned or wrong-key documents are refused and audited |
| Spoofing the device | Another device pushes rows under this pairing | Device Ed25519 key, seed in secure storage; the portal verifies every segment's signature and the install fingerprint |
| Tampering in transit or at rest | A row edited before push | Hash chain verified by the portal all or nothing; the device flags `chainRejected` and stops; the Core's append-only triggers block edits in the first place |
| Repudiation | Dispute over what was shared and when | Append-only audit log on the device (pairing, consent, each push and pull, each refusal); the portal keeps its own |
| Information disclosure | Data leaves without consent; a token lands in a backup | `canSync` requires paired and consented; the token and device seed live in platform secure storage, prefixed per feature; the transport interface names every message that may cross |
| Denial of service | Portal outage blocks therapy | Sync is asynchronous to therapy; exponential backoff; the Core's gate uses the stored prescription offline |
| Elevation of privilege | A feature reads the ledger or secrets without declaring `dataExport`; a disabled feature keeps syncing | Kernel disables undeclared use at first access and refuses both to a disabled feature |

Open for the external review: the portal's own controls, certificate pinning in the app transport, key rotation for the clinician (today a new key means a new pairing), and the handling of a lost device (unpair from the portal revokes the token; the device then drops the pairing on its next attempt).

## Out of scope

The portal's server-side processing and hosting, which enter with the portal project's own review.

## Open questions

- Whether biometric unlock should be allowed for the parent gate at all on shared family devices (default: allowed, with PIN fallback and a settings toggle).
- Whether to support multiple children per device in Phase 1 (default: yes, each with its own profile and ledger scope).
