# Risk register

ISO 14971-style register for Binocula. Each risk names its hazard, the harm it could cause, the control that mitigates it, where that control lives, and how the control is verified. Reviewed and extended at every gate; the gate report records the review.

Severity: S1 harm to the child or loss of clinical data; S2 therapy not delivered as prescribed or wrong figures to a clinician; S3 inconvenience.

| Id | Hazard | Harm | Sev | Control | Lives in | Verified by |
|---|---|---|---|---|---|---|
| R01 | Wrong eye configured as amblyopic | Strong eye trained, weak eye further suppressed | S1 | Eye set only behind the parent gate, confirmed on the pre-flight screen with a left/right illustration each session; clinician prescription overrides local entry | Core profile, session shell, F5 | Usability round; unit test that encoder channel follows profile |
| R02 | Fellow-eye contrast raised too fast | Binocular combination lost; child disengages | S2 | Ramp changes at most once per day, only after a qualifying day, in clinician-set steps; difficulty report steps down | Core therapy engine, RAMP.md | Vectors; clinician review of defaults |
| R03 | Fellow-eye acuity loss unnoticed (reverse amblyopia) | Vision loss in the good eye | S1 | Fellow-eye acuity recorded at every follow-up; therapy pauses when a follow-up is overdue; F6 flags a 2-line drop | C6, S1 requirements; Core, F2, F5, F6 | Integration test of overdue pause; F6 agreement study |
| R04 | New diplopia or eye turn goes unreported | Persistent double vision | S1 | One-tap adverse-event report; safety pause until cleared; diplopia screen at follow-ups | F2, Core safety pause, F5 | Usability round; unit test of pause gating |
| R05 | Dose over-counted | Clinician believes treatment delivered when it was not | S2 | Device-logged ticks only; pauses and attention counted separately; tamper-evident chain | Core ledger, LEDGER_HASHING.md | Kill test; chain example; F4 accuracy study |
| R06 | Dose lost on crash or power loss | Under-reporting; wasted sessions | S2 | One-second batched writes with full sync; crash recovery of open sessions | Core ledger | Kill harness, at most 1 s lost |
| R07 | Phone held too close for long periods | Accommodation strain; possible myopia contribution | S2 | Distance defaults per form factor; allowed range per device profile; F4 live distance nudge and pause | Specs/devices, Core geometry, F4 | Profile table; F4 study |
| R08 | Anaglyph crosstalk leaks full-contrast image to the fellow eye | Therapy ineffective | S2 | F1 calibration with measured crosstalk under 5 percent; recommended glasses model | F1, RENDER.md 7.1 | F1 gate on 3 glasses and 6 devices |
| R09 | Stutter or lag during playback | Child stops using the app; dose not delivered | S2 | Per-tier budgets; stages dropped before frames; features off the render thread | Engines, kernel watchdog | Nightly device performance suite |
| R10 | Child data exposed | Privacy harm; legal exposure | S1 | No identity in Core profile; encrypted database; no third-party SDKs; network only in declared features with consent; camera frames never leave the plugin | Core security, lint, manifests | Security scan; threat model review per gate |
| R11 | Child distress or frustration | Refusal to continue; family stress | S3 | No countdowns, pause always available, no loss-aversion mechanics, short blocks | Session shell, F3 rules | Usability rounds |
| R12 | Arithmetic on gamma-encoded values misrepresents contrast | Effective contrast differs from the prescribed percent | S2 | Documented as v1 simplification; constant across devices; candidate revision after clinical review | RENDER.md section 2 | Clinician review at Core gate |
| R13 | Mask and blur defaults are estimates | Therapy weaker than cleared products | S2 | Exposed as data; orthoptist review required at Core gate; logged per tick for later analysis | therapy_geometry.json | Core gate sign-off |
| R14 | Unknown device reports wrong pixel density | Mask and blur sizes wrong in degrees | S2 | Computed profile marked unconfirmed; F1 physical size check required before first session | Core geometry, F1 | Unit test of unconfirmed gating |
| R15 | Feature failure breaks a session | Dose not delivered | S2 | Feature isolation: throw disables feature only; watchdog cancels slow handlers | Kernel | Kit conformance isolation test |
| R16 | Parent gate bypassed by the child | Prescription changed; data exported | S2 | PIN with lockout; biometrics as convenience only; all settings behind the gate | Core security | Security test of bypass attempts |
