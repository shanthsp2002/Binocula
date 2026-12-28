# Home Acuity Check (`f6_acuity`)

A parent-proctored symbol-matching acuity screen of each eye between clinic visits, labelled monitoring only, with a two-line loss flagged to the parent dashboard and the clinician.

Status: Dart logic built, tested and integrated with the Core kernel beside F2 (see `docs/gates/F6.md`). The symbol drawings, the distance guide, the matching card and the parent screens arrive with the app shell; the agreement study against clinic acuity is open.

| Field | Value |
|---|---|
| Extension points | uiFlow, uiSlotParentSettings, capabilityProvider, eventSubscribe, eventPublish |
| Publishes | AdverseEventReported (kind `acuityChange`), SafetyPauseRaised (system, reason `acuityDrop`) |
| Subscribes | PrescriptionUpdated (a new prescription makes a check due) |
| Stages | none |
| Provides | acuityCheck (`AcuityCheckProvider`: latest summary and a stream) |
| Requires | none |
| Network | False |
| Camera | False |
| Stores personal data | True (acuity results and baselines are health data) |
| Child facing | True (the child matches symbols; the parent proctors) |
| Storage schema | 1: key-value records `result.*`, `baseline.*`, `lastDate`, `due` |

## Modules

| File | What it does |
|---|---|
| `lib/f6_acuity.dart` | Entry point: manifest, `startCheck`, `complete` (store, baselines, flags, events), clinic baselines, due logic, settings status, the capability |
| `lib/src/optotypes.dart` | LEA and HOTV sets, logMAR to arcminutes to pixels with the Kit's optics formula, the stroke-width floor, crowding geometry, `OptotypeSpec` for the shell |
| `lib/src/staircase.dart` | `EyeTest`: single-symbol descent, then five-symbol lines scored letter by letter; `EyeResult` |
| `lib/src/results.dart` | `AcuityResult`, `Baseline`, the drop rule, `AcuityBook` history |

## Rules it keeps

- **Sized exactly.** Every optotype is computed from the device's pixel density and the measured test distance with the same formula the Core uses for therapy; lines whose stroke would fall under two pixels are not shown, and the result says where the floor was.
- **Fellow eye first.** The safety eye (S1) is tested before the amblyopic eye, each with crowding bars.
- **Baselines.** The clinic value the parent enters behind the gate, else the first home check per eye. A child who cannot do the test sets no baseline.
- **Two lines is a flag.** Fellow eye: a severe adverse-event report and a system `acuityDrop` pause, which the Core holds until a clinician clears it. Amblyopic eye: a moderate report only. Improvement is never flagged.
- **Monitoring only.** Every result carries `monitoringOnly: true`; the feature never changes the prescription.

Exit gate: the generic feature gate in the design document, section 11.5, plus the addition in section 6: agreement study against clinic acuity.
