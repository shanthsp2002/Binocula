# Threat model

Version 0 (Phase 0). Updated at every gate. Scope: the app on the family's device, its local data, and the boundaries to features, engines, the camera and, later, the clinician portal.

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

## Out of scope in Phase 0

The clinician portal, sync transport, and any server-side processing. They enter the model at F5's gate with their own review.

## Open questions

- Whether biometric unlock should be allowed for the parent gate at all on shared family devices (default: allowed, with PIN fallback and a settings toggle).
- Whether to support multiple children per device in Phase 1 (default: yes, each with its own profile and ledger scope).
