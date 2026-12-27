# Calibration (`f1_calibration`)

Guides the parent through glasses, anaglyph crosstalk and physical screen-size calibration so therapy geometry and colour separation are correct on this device.

Status: Phase 0 stub. Manifest complete; behaviour arrives in this feature's own phase.

| Field | Value |
|---|---|
| Extension points | capabilityProvider, uiFlow, uiSlotParentSettings, eventPublish |
| Publishes | CalibrationUpdated |
| Subscribes | none |
| Stages | none |
| Provides | calibrationMatrix |
| Requires | none |
| Network | False |
| Camera | False |
| Stores personal data | False |
| Child facing | False |

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions listed for this feature in section 6.
