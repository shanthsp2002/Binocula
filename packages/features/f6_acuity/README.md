# Home Acuity Check (`f6_acuity`)

A supervised at-home visual acuity screen for each eye between clinic visits, flagging drops for the clinician.

Status: Phase 0 stub. Manifest complete; behaviour arrives in this feature's own phase.

| Field | Value |
|---|---|
| Extension points | uiFlow, uiSlotParentSettings, capabilityProvider, eventSubscribe |
| Publishes | none |
| Subscribes | PrescriptionUpdated |
| Stages | none |
| Provides | acuityCheck |
| Requires | none |
| Network | False |
| Camera | False |
| Stores personal data | False |
| Child facing | True |

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions listed for this feature in section 6.
