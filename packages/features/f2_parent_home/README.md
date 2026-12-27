# Parent Home (`f2_parent_home`)

The parent's dashboard: adherence at a glance, prescription behind the gate, adverse-event reporting, safety pauses and reminders.

Status: Dart logic built, tested and integrated with the Core kernel (see `docs/gates/F2.md`). The Flutter card, settings section and report flow are thin views over `F2ParentHomeFeature` and arrive with the app shell.

| Field | Value |
|---|---|
| Extension points | uiSlotHome, uiSlotParentSettings, uiFlow, eventSubscribe, eventPublish, scheduler, capabilityProvider |
| Publishes | AdverseEventReported, SafetyPauseRaised, SafetyPauseCleared |
| Subscribes | SessionEnded, SafetyPauseRaised, SafetyPauseCleared, PrescriptionUpdated |
| Stages | none |
| Provides | safetyPauseSource |
| Requires | prescription |
| Network | False |
| Camera | False |
| Stores personal data | True (per-day adherence totals, pauses raised here, reminder time; no free text beyond the parent's own notes, which go to the ledger, not here) |
| Child facing | False |
| Storage schema | 1: key-value records `day:<date>`, `pause:<id>`, `pauses`, `reminder`, `adherence.lastSeq` |

## Modules

| File | What it does |
|---|---|
| `lib/f2_parent_home.dart` | Entry point: manifest, registration, `reportSymptom`, `clearPause`, `dashboard`, `restoreReminders`, `acknowledgePrescription` |
| `lib/src/adherence.dart` | `AdherenceBook`: per-day totals from `SessionEnded` envelopes (date from the event's wall-clock time, idempotent by ledger sequence), ranges and streaks |
| `lib/src/dashboard.dart` | `DashboardSnapshot` and `buildDashboard`: today and week against the prescription, last 7 days, streak, next follow-up and days left, follow-up overdue, escalation when 14-day adherence is under 50 percent |
| `lib/src/safety.dart` | Report kinds and severities, which reports pause therapy, `PauseBook` of pauses raised here |
| `lib/src/reminders.dart` | `ReminderSettings` and `Reminders`: the family's time, requested from the Core scheduler, refusals remembered |

## How it fits

- Reads the prescription summary through `context.capability<PrescriptionProvider>(Capability.prescription)`; the Core's `LocalPrescriptionProvider` is the default provider, F5 may replace it.
- Publishes to the Kernel, which validates every payload against `Specs/schemas/events.schema.json` and ledgers it with source `f2_parent_home`.
- The Core's `SafetyPauseRegistry` records the pauses and `checkTherapyGate` refuses to start a session while one is open; this feature only raises and clears them.
- Reminders go through `context.scheduler`; the Core refuses quiet hours (21:00 to 07:00 by default) and more than two daily reminders per feature.

Exit gate: the generic feature gate in the design document, section 11.5, plus the addition in section 6: every dashboard figure reproduced from ledger events by an independent test (`packages/integration/test/f2_in_kernel_test.dart`).
