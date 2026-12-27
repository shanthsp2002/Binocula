# Gaze and Presence (`f4_gaze`)

Uses the front camera to detect presence, estimate viewing distance and track gaze, feeding attention into dose and driving the fixation blur stage.

Status: Phase 0 stub. Manifest complete; behaviour arrives in this feature's own phase.

| Field | Value |
|---|---|
| Extension points | dosePolicyHook, geometryProvider, stageHandle, capabilityProvider, eventPublish, uiFlow |
| Publishes | AttentionSample |
| Subscribes | none |
| Stages | fixationBlur |
| Provides | presence, gaze, distance |
| Requires | none |
| Network | False |
| Camera | True |
| Stores personal data | False |
| Child facing | False |

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions listed for this feature in section 6.
