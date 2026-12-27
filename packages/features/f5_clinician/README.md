# Clinician Link (`f5_clinician`)

Pairs the device with a clinician, receives signed prescriptions, syncs the dose ledger and manages follow-up schedules.

Status: Phase 0 stub. Manifest complete; behaviour arrives in this feature's own phase.

| Field | Value |
|---|---|
| Extension points | capabilityProvider, uiFlow, uiSlotParentSettings, eventPublish, eventSubscribe, dataExport, scheduler |
| Publishes | PrescriptionUpdated |
| Subscribes | SessionEnded, AdverseEventReported |
| Stages | none |
| Provides | prescription, sync |
| Requires | none |
| Network | True |
| Camera | False |
| Stores personal data | True |
| Child facing | False |

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions listed for this feature in section 6.
