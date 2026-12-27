# Parent Home (`f2_parent_home`)

The parent's dashboard: adherence at a glance, prescription behind the gate, adverse-event reporting, safety pauses and reminders.

Status: Phase 0 stub. Manifest complete; behaviour arrives in this feature's own phase.

| Field | Value |
|---|---|
| Extension points | uiSlotHome, uiSlotParentSettings, uiFlow, eventSubscribe, eventPublish, scheduler, capabilityProvider |
| Publishes | AdverseEventReported, SafetyPauseRaised, SafetyPauseCleared |
| Subscribes | SessionEnded, SafetyPauseRaised, SafetyPauseCleared, PrescriptionUpdated |
| Stages | none |
| Provides | safetyPauseSource |
| Requires | none |
| Network | False |
| Camera | False |
| Stores personal data | True |
| Child facing | False |

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions listed for this feature in section 6.
