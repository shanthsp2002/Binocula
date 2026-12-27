# Evidence-Based Requirements for a Children's Amblyopia Treatment App

Research report prepared for the Binocula project. Date: 27 December 2026.

## 1. Scope and how to read the evidence grades

The question: what should a mobile/tablet (or headset) app that helps children aged roughly 3 to 12 with amblyopia improve visual acuity and stereopsis be required to do, if it is grounded in peer-reviewed research and expert clinical guidance?

Method: a five-angle web search (clinical trials, regulated devices, adherence, safety, regulatory) followed by targeted searches on every gap. Full-text fetches of most primary sources (Cochrane, AAO, FDA, PubMed Central) were blocked by this session's network policy, so most figures below come from indexed abstracts, trial registrations, FDA summaries and reputable secondary summaries rather than from the full papers. One cluster of findings (home-use adherence, from the BRAVO trial analysis) passed a formal three-reviewer adversarial verification; everything else should be treated as well-sourced but not independently re-verified against the full text. Where two sources disagree on a number, both are given.

Evidence grade used in the requirements tables:

| Grade | Meaning |
|---|---|
| A | Multiple RCTs or a systematic review, consistent direction |
| B | One good RCT, or an FDA/AAO primary document |
| C | Observational, retrospective, pilot, manufacturer-reported, or a single secondary source |
| R | Regulatory or legal requirement (binding regardless of evidence) |

## 2. Executive summary

1. **Dichoptic (two-eye, contrast-rebalanced) digital treatment can work, but only certain designs have.** The two FDA-cleared products, Luminopia One (passive video, VR headset) and CureSight (passive video, eye-tracking blur, anaglyph glasses), each showed about 1 to 1.8 extra lines of acuity over 12 to 16 weeks in RCTs with adherence above 85 percent. Three successive PEDIG trials of dichoptic iPad games (falling blocks, then Dig Rush) were indeterminate or null, with adherence of 22 to 58 percent. The difference tracks engagement and dose delivered, not the dichoptic principle.
2. **Independent syntheses remain cautious.** The 2022 Cochrane review found the evidence insufficient to recommend binocular treatment in routine practice. A 2025 meta-analysis of video-based dichoptic therapy versus patching found no significant difference with very low certainty. The app must therefore be positioned as a clinician-supervised option alongside glasses, patching and atropine, never as a proven replacement.
3. **Passive video beats active games for young children.** Pooled adherence is about 84 percent for movie-based therapies versus 68 percent for games, and children under about 5.5 years could not understand game mechanics in one trial. The content model should be contrast-rebalanced streamed video for ages 3 to 7, with games as an optional layer for older children.
4. **Adherence must be measured by the device, never by parents.** Parents and children over-reported use in diaries even when they knew the app was logging. The app's own logs, ideally with attention or gaze signals, are the only acceptable compliance record.
5. **The prerequisite workflow is clinical, not digital.** Diagnosis by an eye-care professional, full refractive correction worn during treatment, a spectacle-adaptation period, baseline and follow-up acuity and alignment checks every 2 to 3 months, a diplopia screen, and recurrence surveillance for a year after stopping are all required by AAO guidance and by the FDA special controls.
6. **In the US this is a Class II medical device** (21 CFR 886.5500, product code QQU) with published special controls. In the EU it is at least Class IIa software under MDR Rule 11. Children's privacy law (COPPA as amended in 2025, GDPR Article 8, UK Children's Code) applies on top.

## 3. What the clinical evidence says

### 3.1 Benchmarks: patching and atropine (what the app must match)

| Finding | Source |
|---|---|
| Daily atropine 1 percent was equivalent to 6 or more hours of daily patching in 419 children under 7 (3.7 vs 3.6 lines at 2 years; still equivalent at 15 years). | PEDIG ATS1, NEI summary |
| 2 hours of daily patching equals 6 hours for moderate amblyopia; 2 hours of patching equals a Bangerter filter. | PEDIG, NEI summary |
| Ages 7 to 12: weekend atropine vs 2 h/day patching gained 7.6 vs 8.6 letters at 17 weeks. | PEDIG, NEI summary |
| Expected standard-of-care gain is roughly 1.5 to 3.5 lines over 4 to 6 months, larger in younger and treatment-naive children. | PEDIG trials (NEI summary) |

### 3.2 Dichoptic and binocular trials in children

| Trial | Design | Dose | Result | Adherence | Grade |
|---|---|---|---|---|---|
| PEDIG ATS18, Holmes 2016 (JAMA Ophthalmol) | 385 children 5 to <13; falling-blocks iPad game vs 2 h/day patching, 16 weeks | 1 h/day | Game 1.05 lines vs patching 1.35 lines; adjusted difference 0.31 lines, upper CI 0.53 exceeded 0.5-line non-inferiority margin (indeterminate, post hoc favoured patching). Treatment-naive 5 to 7 year olds: 2.5 vs 2.8 lines. Diplopia uncommon and equal between arms. | 22 percent completed >75 percent of prescribed play | A |
| PEDIG Dig Rush, 7 to 12 years, Holmes 2019 (Ophthalmology) | 138 children, 96 percent previously treated; Dig Rush iPad game plus glasses vs glasses alone | 1 h/day, 5 d/wk, 8 weeks | No acuity or stereoacuity benefit at 4 or 8 weeks (difference -0.3 letters, P = 0.71) | about 56 to 58 percent completed >75 percent | A |
| PEDIG ATS20 Dig Rush, 4 to 6 years, Manny 2022 (Optom Vis Sci) | 182 children; Dig Rush plus glasses vs glasses alone after refractive adaptation | 1 h/day, 5 d/wk | 4 weeks: 1.1 vs 0.6 lines (difference 0.5, 95.1 percent CI 0.1 to 0.9, significant). 8 weeks: 1.3 vs 1.0 lines (inconclusive). Authors recommend changing the contrast-increment algorithm and game implementation. | not stated in snippet | B |
| PEDIG binocular game, 13 to 16 years | Game vs patching | | No better, possibly worse, than patching | 13 percent | B |
| BRAVO, Gao 2018 (JAMA Ophthalmol) with adherence analysis Gao 2021 (Clin Exp Optom) | 115 participants age 7 to adult; dichoptic falling-blocks game on iPod Touch with red/green glasses vs placebo game, 6 weeks | 1 to 2 h/day | No acuity difference vs placebo; no dose-response | Logged 65 percent (SD 37) of minimum prescribed; sessions averaged 21.5 min with a pause every 4.1 min; children 7 to 12 had shorter, more interrupted sessions than teens and adults (P < 0.0001); diaries over-reported vs logs | A (verified 3-0) |
| Luminopia One pivotal, Xiao 2022 (Ophthalmology) | 105 children 4 to 7 at 21 US sites; dichoptic video in VR headset plus glasses vs glasses alone, 12 weeks; stopped early for success | 1 h/day, 6 d/wk | 1.8 vs 0.8 lines; difference 1.0 line (P = 0.0011); benefit held in the 84 percent previously treated; no stereoacuity difference; no serious adverse events; treatment-related adverse events 25 percent vs 13.6 percent (headache, acuity change in either eye, new heterotropia); primary outcome missing for 15 of 105 | median 86 to 88 percent (IQR 61 to 99) by device log | B |
| Luminopia real-world (PUPiL registry, Cleveland Clinic 2026) | 84 children, mean age 7.2, mean use 8.3 months | | Acuity stable about 10 months after stopping in a 27-child subgroup, 1 recurrence; registry median adherence 83 percent | 83 percent | C |
| CureSight pivotal, Wygnanski-Jaffe 2023 (Ophthalmology) | 103 children 4 to <9 (anisometropic, small-angle strabismic, mixed); eye-tracking dichoptic video with red/blue glasses vs 2 h/day patching, 16 weeks | 90 min/day, 5 d/wk (120 h total) | 0.28 vs 0.23 logMAR gain; 1-line non-inferiority met (90 percent CI -0.008 to 0.076); 79 percent gained 2 or more lines (company figure); no serious adverse events | 91 to 93 percent vs 83 percent, measured by eye tracking | B |
| CureSight follow-ups (Am J Ophthalmol 2024, 2025) | 149 children in the 2025 report; 1-year follow-up of the pivotal cohort | | 2025: non-inferior in mITT (difference 0.034 logMAR), superior per protocol by 0.05 logMAR, no stereoacuity difference. 1 year: gains largely stable; recurrence 5.3 percent at 12 weeks and 20.4 percent at 1 year. Authors include company employees. | 94.0 vs 83.9 percent | B |
| Jost and Birch 2022 (Sci Rep) | 65 children 3 to 7; contrast-rebalanced dichoptic movies vs 14 h/week patching | 3 movies/week | 2 weeks: 0.07 vs 0.06 logMAR (no difference); continued viewing reached 0.15 to 0.18 logMAR by 6 weeks | | B |
| BALANCE phase 2a, 2024 (children 3 to 8) | 32 children; balanced binocular viewing of movies vs occlusion, 16 weeks | | Feasibility trial; suppression (balance point) fell with occlusion, not with BBV; one transient diplopia, two headache withdrawals; earlier cohort used 89 percent of prescribed time | 89 percent (earlier cohort) | C |
| Vivid Vision VR (small RCT, n = 21, ages 4 to 12) | VR games vs patching | | Acuity 0.30 vs 0.20 logMAR, stereoacuity 1.70 to 1.40 log arcsec, neither significantly different from patching; AMBER crossover (n = 30, ages 6 to 35) is a preprint | | C |
| Bynocs AmblyGo | 161 children 4 to 13 retrospective; 23 children quasi-experimental; adult cohorts | 30 min/day, 5 d/wk, 6 weeks | Uncontrolled gains reported; advisory ties to the company; no independent controlled paediatric trial found | | C |

### 3.3 Systematic reviews and meta-analyses

| Review | Conclusion | Grade |
|---|---|---|
| Cochrane CD011347 (2022 update), binocular vs occlusion, ages 3 to 8 | Only one RCT qualified; moderate-certainty evidence that 16 weeks of binocular iPad treatment gives acuity gains comparable to patching; no data on stereopsis, contrast sensitivity, recurrence or long-term safety; evidence insufficient to recommend binocular treatment in routine practice. | A |
| PLOS ONE 2021 meta-analysis of binocular RCTs (PMC8500435) | No convincing evidence that binocular treatment is an effective alternative to patching; may be a supplement; might be superior only if compliance is achieved. | A |
| Ophthalmology 2025 meta-analysis, video-based dichoptic vs patching | No significant difference in acuity change (SMD -0.24, 95 percent CI -0.53 to 0.05, I² 79 percent, very low certainty). | A |
| Journal of Optometry 2025 adherence meta-analysis | Pooled adherence to home digital tools 74.2 percent (SD 21.9); games 68.4 percent vs movies 84.0 percent (P = 0.038; another passage of the paper gives 68.0 vs 85.1). Objectively monitored studies showed larger stereoacuity gains. | A |
| Cochrane CD015820 (July 2025), adherence interventions in children | No intervention (education, rewards, reminders, digital) reliably improved patching adherence; in six digital-vs-non-digital comparisons adherence was the same or worse with the digital tool; very low certainty; calls for objective adherence tracking and reporting of both percent and total hours. | A |
| Tan 2021 (Graefe's), barriers in young children | Of 17 children (median 6.2 years) starting a dichoptic VR game, 10 did not finish; children under 5.5 could not understand the game; loss of interest affected 47 percent at all ages. | C |
| FAVAS gamification study (JMIR Pediatr Parent 2023) | A redesigned, more gamified tablet version raised objectively logged adherence versus the 2015 version; retrospective, single group. | C |

### 3.4 Pending evidence to watch

- **PEDIG ATS23 (NCT06380517)**: Luminopia One 1 h/day 6 d/wk vs patching 2 h/day, 26 weeks, about 238 children aged 4 to 7, non-inferiority margin 0.0625 logMAR. Recruiting as of February 2026, primary completion estimated July 2027. This will be the first independent head-to-head of a cleared video therapy against patching.
- **PEDIG dichoptic trial in 8 to 12 year olds (NCT06524882)**: protocol published, results pending.
- Both 2024 PEDIG protocols attribute the weak earlier game results partly to short, sporadic sessions.

## 4. What the cleared devices actually do (design benchmark)

| Attribute | Luminopia One | CureSight (NovaSight) | Dig Rush (PEDIG, not cleared) |
|---|---|---|---|
| Regulatory status | FDA De Novo DEN210005 (Oct 2021), 510(k) K243819 (Apr 2025); prescription only | FDA 510(k) Oct 2022; US launch Dec 2022 | Research only |
| Labeled ages | 4 to 7 initially; 4 to <13 after 2025 clearance (anisometropic and/or mild strabismic amblyopia) | Trial ages 4 to <9; labeled age not confirmed | 4 to 12 in trials |
| Display | Commercial VR head-mounted displays, software only; not studied below 52 mm interpupillary distance | Tablet/monitor with eye tracker | iPad |
| Eye separation | Separate image per eye in headset | Red/blue anaglyph glasses | Red/green anaglyph glasses |
| Fellow-eye attenuation | Contrast reduced to about 15 percent (secondary source) plus six complementary dichoptic masks rotating every 30 seconds | Real-time blur of the fellow eye's central (fixation) region driven by gaze tracking | Fellow eye starts at 20 percent contrast, amblyopic eye 100 percent; contrast changes only after 15 or more minutes of play the previous day: +10 percent on success, -5 percent on failure (protocol describes finer steps, e.g. 20 to 22 percent) |
| Content | Streamed children's TV and movies, large licensed library | Any streamed video content | Action game |
| Dose | 1 h/day, 6 d/wk, 12 weeks; safety and effectiveness beyond 12 weeks not evaluated at De Novo | 90 min/day, 5 d/wk, 16 weeks | 1 h/day, 5 d/wk |
| Prerequisite | Full refractive correction worn under headset; stable glasses wear | Refractive correction stabilized; exclusion of large-angle strabismus and ocular pathology | Spectacle adaptation before randomization |
| Compliance measurement | Device log (median 86 to 88 percent in trial) | Eye tracking confirms eyes on screen (91 to 94 percent) | Game log |
| Primary safety endpoint | Fellow-eye acuity | Fellow-eye acuity, diplopia | |

## 5. Prioritized requirements

Priority: **P0** = must have before any clinical use; **P1** = should have for a credible, approvable product; **P2** = valuable but can follow.

### 5.1 Clinical workflow and eligibility

| # | Requirement | Priority | Grade | Basis |
|---|---|---|---|---|
| C1 | Treatment is available only after diagnosis of unilateral amblyopia by an ophthalmologist or optometrist and is linked to a supervising clinician account (prescription model). | P0 | R, B | AAO PPP 2022; Luminopia prescription-only labeling; 21 CFR 886.5500 |
| C2 | Enforce full refractive correction as a prerequisite: record the current spectacle prescription and date, require glasses to be worn during every session, and block treatment start until a clinician confirms an optical-adaptation period is complete. | P0 | A | AAO PPP (correct ametropia first); PEDIG ATS20 refractive-adaptation design; Luminopia and CureSight eligibility |
| C3 | Target population for v1: ages 4 to 7 (strongest evidence), extendable to 4 to 12 with anisometropic and/or mild strabismic amblyopia. Exclude large-angle or constant strabismus, ocular pathology, and children unable to tolerate the viewing hardware. Children under 4 only under a research protocol. | P0 | B | Luminopia labels 4 to <13; CureSight 4 to <9; PEDIG 4 to 6 positive at 4 weeks, 7 to 12 null in previously treated children; Tan 2021 (under 5.5 cannot follow games) |
| C4 | Record baseline amblyopic-eye and fellow-eye best-corrected acuity (logMAR), stereoacuity, ocular alignment and a diplopia questionnaire before treatment, entered or verified by the clinician. | P0 | B | Trial protocols NCT03608150, NCT04785690; AAO PPP |
| C5 | Prescribe a default course of 1 h/day, 5 to 6 days/week for 12 weeks (video model), with clinician override of daily minutes, days per week and course length; show cumulative hours delivered against the course target. | P0 | B | Luminopia 1 h x 6 d x 12 wk; CureSight 90 min x 5 d x 16 wk; Cochrane 2025 asks for both percent and total hours |
| C6 | Build in clinician follow-up at 4 weeks and 12 weeks (and every 2 to 3 months while treating), with an in-app prompt that treatment pauses if a follow-up is overdue by a configurable margin. | P0 | B | AAO: follow-up 2 to 3 months after initiation; Luminopia showed significant gains by week 4; De Novo limits labeled duration to 12 weeks |
| C7 | Support a post-treatment surveillance schedule for 12 months with reminders for acuity checks, because about one quarter of successfully treated children relapse within a year (20.4 percent at 1 year after CureSight). | P1 | A | AAO PPP; CureSight 1-year follow-up |
| C8 | Support a taper or maintenance mode (reduced days per week) rather than an abrupt stop, configurable by the clinician. | P1 | B | AAO: abrupt cessation of heavy patching raises recurrence; maintenance options listed in PPP |
| C9 | Provide an in-app or companion home acuity test for interim monitoring, labeled as parent monitoring only and not a substitute for clinic testing; flag any loss of 2 or more lines in either eye. | P2 | C | Amblyopia Tracker app (no significant home vs clinic difference in 23 children); supervised remote testing showed good agreement |

### 5.2 Dichoptic presentation and content

| # | Requirement | Priority | Grade | Basis |
|---|---|---|---|---|
| D1 | Present content dichoptically: amblyopic eye at full contrast, fellow eye attenuated, so that the child must use both eyes to see the whole image. Support at least one validated separation method: per-eye rendering in a headset, or anaglyph (red/green or red/blue) glasses on a flat screen. Headset mode must respect the interpupillary-distance range of the hardware (Luminopia was not studied below 52 mm). | P0 | B | Luminopia, CureSight, PEDIG designs |
| D2 | Default content model for ages 3 to 7 is passive, contrast-rebalanced streamed video (cartoons, children's shows) with complementary image masks or regional blur so that fellow-eye attenuation cannot be defeated by watching with one eye. | P0 | A | Adherence 84 percent movies vs 68 percent games (J Optom 2025); Luminopia and CureSight both video; Tan 2021 |
| D3 | Implement adaptive fellow-eye contrast: start around 15 to 20 percent of the amblyopic eye's contrast, raise it in small steps only after a minimum of 15 minutes of use on the previous day with successful performance, lower it on failure. Expose the ramp parameters to the clinician. | P0 | B | Dig Rush algorithm (20 percent start, +10/-5 percent, 15-minute rule); Luminopia about 15 percent; ATS20 authors asked for a better increment algorithm |
| D4 | Rotate masks or attenuation patterns frequently (Luminopia rotates six masks every 30 seconds) to prevent the child adapting to one layout. | P1 | C | Secondary description of Luminopia |
| D5 | If eye tracking is available on the device, use gaze to confirm both eyes are on the screen and to apply fellow-eye blur to the fixation region in real time. Eye tracking also yields the most trustworthy adherence signal (CureSight 91 to 94 percent). | P1 | B | CureSight RCTs |
| D6 | Any game layer (for ages 7 plus) must be built so that the game is unwinnable without binocular combination, with the same contrast-ramp rules as video, and must be validated separately for efficacy, since engaging games (Dig Rush) still failed to show benefit. | P1 | A | PEDIG Dig Rush 2019; Cochrane 2022 |
| D7 | Calibrate anaglyph colour filters per display (colour profile and brightness check at setup) so that crosstalk does not leak the full-contrast image to the fellow eye. | P1 | C | Standard anaglyph practice; no trial measured crosstalk, so treat as engineering requirement |
| D8 | Keep content library large and age-appropriate; content availability drove adherence in video trials. Licensing is a product requirement, not a research one. | P1 | C | Luminopia content library descriptions |

### 5.3 Adherence, engagement and compliance monitoring

| # | Requirement | Priority | Grade | Basis |
|---|---|---|---|---|
| A1 | Log every session automatically: start and end time, elapsed time, active-viewing time, pauses, contrast level, content watched, device and glasses mode. Logs are the single source of truth for adherence; parent diaries are supplementary only. | P0 | A (verified) | BRAVO diaries over-reported vs logs; occlusion-dose-monitor literature (41 to 58 percent true patching compliance); Cochrane 2025 recommends objective measurement |
| A2 | Count dose as sustained binocular-viewing minutes (screen in view, both eyes engaged if trackable, not paused), not as nominal session minutes. Report both percent of prescribed and total hours. | P0 | A (verified) | BRAVO sessions 21.5 min with pauses every 4.1 min; Cochrane 2025 reporting recommendation |
| A3 | Design for short, high-engagement sessions for young children: allow the daily hour to be split into 2 to 3 blocks of 15 to 30 minutes, with pauses handled gracefully and the dose accounting unaffected. | P0 | B | BRAVO: children 7 to 12 had shorter, more interrupted sessions; Bynocs protocols used 30-minute sessions |
| A4 | Provide a parent dashboard (daily and weekly minutes vs target, streaks, next follow-up) and a clinician dashboard (same data plus contrast progression, adverse-event reports, acuity history), fed only from logged data. | P0 | B | Trial designs; Cochrane 2025 call for structured tracking |
| A5 | Reminders and scheduling (push notifications at a family-chosen time, calendar integration) with escalation to the clinician when adherence falls below a threshold (for example under 50 percent for two weeks). | P1 | B | Under-dosing was the dominant failure mode in PEDIG and BRAVO |
| A6 | Gamification (rewards, badges, progress stories) is permitted but must not be assumed to work: ship it behind feature flags and measure its effect on logged adherence, since the 2025 Cochrane review found no reliable adherence gain from such tools and digital tools sometimes did worse. | P1 | A | Cochrane CD015820; FAVAS 2023 (positive but retrospective) |
| A7 | Make the hardware step easy for small children: glasses over spectacles must fit, headset weight and fit must suit ages 4 to 7, and setup must take under 2 minutes. Fit problems and loss of interest were the main reasons for dropout. | P1 | C | Tan 2021; Luminopia IPD limit |
| A8 | Treat teenagers as a different product problem: PEDIG adherence in 13 to 16 year olds was 13 percent; do not extrapolate the children's design upward. | P2 | B | PEDIG adolescent trial |

### 5.4 Safety and clinical monitoring

| # | Requirement | Priority | Grade | Basis |
|---|---|---|---|---|
| S1 | Primary safety signal is fellow-eye acuity (reverse amblyopia). Require fellow-eye acuity at every clinic visit and surface a hard alert if it drops. | P0 | B | Fellow-eye acuity was the primary safety endpoint in the Luminopia and CureSight trials |
| S2 | Screen for diplopia at baseline and at every follow-up with a standardized questionnaire; give parents an in-app way to report new double vision, new eye turn or headaches, and pause treatment pending clinician review when they do. | P0 | B | Intermittent diplopia and new heterotropia reported in dichoptic trials; intractable diplopia not observed; BALANCE withdrawals for headache |
| S3 | Report treatment-related adverse events in the clinician dashboard: expect headache, eye strain, transient acuity change in either eye, new misalignment (25 percent vs 13.6 percent in the Luminopia trial). | P0 | B | Xiao 2022 independent review |
| S4 | Do not claim durability beyond the evidence: Luminopia's De Novo evaluated 12 weeks; recurrence data exist to 1 year for CureSight. Labeling and marketing must match. | P0 | R, B | DEN210005; CureSight 1-year follow-up; AAO one-quarter recurrence |
| S5 | Cap total daily screen exposure within the prescribed therapy window and let parents see it. Screen time is associated with myopia in observational studies (pooled OR about 2.2 to 2.4; about 21 percent higher odds per extra daily hour), and the AAP advises no more than 1 hour per day of digital media at ages 2 to 5. The therapy hour should replace, not add to, recreational screen time. | P1 | B (association only) | BMC Public Health 2024 meta-analysis; dose-response meta-analysis; AAP guidance cited in PEDIG consent forms |
| S6 | Headset mode: apply the hardware vendor's minimum age and IPD guidance, enforce session breaks, and brightness and distance limits on flat screens. No trial reported headset-specific harm in ages 4 to 7, but the evidence is 12 to 26 weeks long. | P1 | C | Luminopia labeling; absence of long-term data |
| S7 | Never allow self-service escalation of dose; only the clinician can change the prescription. | P0 | R | Prescription-device model; special controls |

### 5.5 Regulatory, privacy, accessibility and validation

| # | Requirement | Priority | Grade | Basis |
|---|---|---|---|---|
| R1 | United States: the product is a Class II "digital therapy device for amblyopia" under 21 CFR 886.5500 (product code QQU) and needs a 510(k) with Luminopia One or CureSight as predicate. Special controls: clinical performance testing on the labeled compatible displays including adverse-event evaluation; software verification, validation and hazard analysis with documented technical specifications; labeling comprehension testing with intended users; labeling that states supported treatment and retreatment duration, validated compatible display devices and a clinical-testing summary. | P0 | R | Federal Register final order 22 Apr 2026 (91 FR 21385); DEN210005; K243819 |
| R2 | European Union and UK: medical device software under MDR Rule 11, at least Class IIa, requiring a notified body. Develop under IEC 62304 (software lifecycle), ISO 14971 (risk management) and IEC 62366-1 (usability engineering, including a summative usability test with children and parents). | P0 | R | MDR Annex VIII Rule 11; MDCG 2019-11 |
| R3 | Children's privacy: comply with the amended COPPA Rule (final 22 Apr 2025, compliance date 22 Apr 2026): verifiable parental consent, separate consent for any third-party disclosure, biometric identifiers (gaze data) treated as personal information, a written data-retention policy and an information-security program. In the EU/UK, GDPR Article 8 (consent age 13 to 16 by country; UK 13) and the UK Age Appropriate Design Code (no dark patterns, high-privacy defaults, data minimisation). | P0 | R | FTC COPPA amendments; GDPR Art. 8; ICO Children's Code |
| R4 | Health data: treatment logs and acuity values are health data. Encrypt at rest and in transit, keep gaze and video telemetry on-device unless consented, and design clinician access under HIPAA (US) or the applicable health-data regime. | P0 | R | Standard health-data obligations |
| R5 | Clinical validation plan: a masked RCT in the target age band against standard care (patching 2 h/day or glasses alone, pre-registered), primary endpoint amblyopic-eye logMAR at 12 to 16 weeks with a non-inferiority margin of 0.5 to 0.625 lines, secondary endpoints stereoacuity, fellow-eye acuity, diplopia, logged adherence, and 12-month recurrence. | P0 | A | ATS18 margin 0.5 lines; ATS23 margin 0.0625 logMAR; Cochrane 2022 gaps (stereopsis, recurrence) |
| R6 | Accessibility: follow WCAG 2.2 AA for parent and clinician interfaces, with large touch targets, audio prompts and non-reading navigation for pre-literate children. No source in this search covered accessibility for amblyopia apps specifically; this is a general software requirement. | P1 | C | General standard; not evidence-specific |
| R7 | Labeling comprehension: test instructions, warnings and the glasses or headset setup with real parents and children before launch (required by the US special controls and IEC 62366-1). | P1 | R | 21 CFR 886.5500 special controls |
| R8 | Publish or register the protocol and report both percent adherence and total hours, as the Cochrane 2025 review recommends, so results can be pooled. | P2 | A | Cochrane CD015820 |

## 6. What the evidence cannot yet tell you

- **Head-to-head against patching for a cleared video therapy** is pending (PEDIG ATS23, due 2027). Until then, the honest positioning is "comparable to patching at 12 to 16 weeks in company-run trials; independent evidence insufficient."
- **Stereopsis**: no RCT of a cleared device has shown a stereoacuity benefit over control. An app that promises depth-perception gains has no evidence to stand on.
- **Durability**: data run to about 1 year and are small; recurrence is 5 to 20 percent in that window.
- **Ages 3 to 4 and 8 to 12**: the positive RCT evidence is concentrated at 4 to 7. Older previously treated children were null in PEDIG; the 8 to 12 PEDIG trial is pending.
- **Which design features move adherence**: the 2025 Cochrane review found no reliable effect of any adherence intervention, so every engagement feature should be treated as a hypothesis to be measured.
- **Myopia risk from the therapy hour**: all evidence is observational; no amblyopia trial measured refractive change.
- **Full-text verification**: most numbers here come from abstracts and summaries. Before citing them in regulatory documents, pull the primary papers listed below.

## 7. Sources

Clinical guidance and syntheses
- AAO Amblyopia Preferred Practice Pattern 2022 (Ophthalmology 2023;130:P136-P178) and 2024 update: https://www.aao.org/preferred-practice-pattern/amblyopia-ppp-2022 and https://www.aao.org/Assets/c345150e-a392-48ac-b707-8d5db695c695/638447356123330000/amblyopia-ppp-2024-update-2-28-24-pdf
- AAO PPP summary benchmarks 2022: https://www.aao.org/Assets/6d856ffd-f9e3-48e0-9d1e-1783f278613a/638090379484830000/ppp-summary-benchmarks-22-pediatric-pdf
- Cochrane CD011347 (2022), binocular vs occlusion ages 3 to 8: https://cochranelibrary.com/cdsr/doi/10.1002/14651858.CD011347.pub3
- Cochrane CD015820 (2025), adherence interventions: https://www.cochranelibrary.com/cdsr/doi/10.1002/14651858.CD015820.pub2/full and plain-language summary https://www.cochrane.org/evidence/CD015820_what-interventions-improve-adherence-amblyopia-treatments-children
- Binocular treatment meta-analysis (PLOS ONE 2021): https://pmc.ncbi.nlm.nih.gov/articles/PMC8500435/
- Video-based dichoptic therapy vs patching meta-analysis (Ophthalmology 2025): https://www.aaojournal.org/article/S0161-6420(25)00680-3/abstract
- Adherence to emerging amblyopia tools, systematic review and meta-analysis (J Optom 2025): https://pmc.ncbi.nlm.nih.gov/articles/PMC13063279/ and https://pubmed.ncbi.nlm.nih.gov/41309334/
- Conventional vs emerging treatments RCT meta-analysis: https://pmc.ncbi.nlm.nih.gov/articles/PMC12942344/
- Diplopia and suppression safety review: https://pmc.ncbi.nlm.nih.gov/articles/PMC7239850
- AAO EyeNet, Binocular Amblyopia Therapies: https://aao.org/eyenet/article/binocular-amblyopia-therapies
- NEI summary of PEDIG Amblyopia Treatment Studies: https://www.nei.nih.gov/research/clinical-trials/results-amblyopia-treatment-study-ats-i-background

PEDIG and other randomized trials
- Holmes et al. 2016, binocular iPad game vs patching, ages 5 to 12 (JAMA Ophthalmol): https://pubmed.ncbi.nlm.nih.gov/27812703/ and https://pmc.ncbi.nlm.nih.gov/articles/PMC5145771
- Holmes et al. 2019, Dig Rush ages 7 to 12 (Ophthalmology): https://pubmed.ncbi.nlm.nih.gov/30352226/ and https://pmc.ncbi.nlm.nih.gov/articles/PMC6402824/
- Manny et al. 2022, Dig Rush ages 4 to 6 (Optom Vis Sci): https://pmc.ncbi.nlm.nih.gov/articles/PMC8919092
- Dig Rush protocols: https://cdn.clinicaltrials.gov/large-docs/90/NCT02365090/Prot_SAP_000.pdf and https://cdn.clinicaltrials.gov/large-docs/52/NCT02983552/Prot_001.pdf
- BRAVO adherence analysis, Gao et al. (medRxiv 2020; Clin Exp Optom 2021): https://www.medrxiv.org/content/10.1101/2020.05.25.20113126v1.full.pdf and https://doi.org/10.1080/08164622.2021.1878834
- BRAVO protocol (Trials 2016): https://doi.org/10.1186/s13063-016-1635-3
- Xiao et al. 2022, Luminopia One pivotal RCT (Ophthalmology): https://pubmed.ncbi.nlm.nih.gov/34534556/ and https://eye.hms.harvard.edu/publications/randomized-controlled-trial-dichoptic-digital-therapeutic-amblyopia
- Luminopia trial registration and protocol: https://clinicaltrials.gov/study/NCT03608150 and https://cdn.clinicaltrials.gov/large-docs/50/NCT03608150/Prot_000.pdf
- Wygnanski-Jaffe et al. 2023, CureSight pivotal RCT (Ophthalmology): https://www.aaojournal.org/article/S0161-6420(22)00835-1/fulltext and summary https://www.ophth.wisc.edu/blog/2023/03/01/an-eye-tracking-based-dichoptic-home-treatment-for-amblyopia-a-multicenter-randomized-clinical-trial/
- CureSight 1-year follow-up (Am J Ophthalmol 2024): https://www.ophth.wisc.edu/blog/2024/06/01/binocular-home-treatment-for-amblyopia-gains-stable-for-one-year
- CureSight registration: https://clinicaltrials.gov/study/NCT04785690
- Jost, Birch et al. 2022, dichoptic movies vs patching ages 3 to 7 (Sci Rep): https://www.nature.com/articles/s41598-022-08010-9 and https://pmc.ncbi.nlm.nih.gov/articles/PMC8905014/
- BALANCE phase 2a feasibility trial: https://pubmed.ncbi.nlm.nih.gov/39079927/ and https://pmc.ncbi.nlm.nih.gov/articles/PMC11407205/
- Tan et al. 2021, barriers to dichoptic treatment in young children (Graefe's): https://pmc.ncbi.nlm.nih.gov/articles/PMC8478762/
- FAVAS gamification study (JMIR Pediatr Parent 2023): https://pediatrics.jmir.org/2023/1/e32282
- Vivid Vision research page and AMBER trial: https://www.seevividly.com/info/Research/VR_Research , https://link.springer.com/article/10.1186/s12886-023-02944-y , https://www.medrxiv.org/content/10.64898/2026.06.12.26355255v1.full
- Bynocs studies: https://pmc.ncbi.nlm.nih.gov/articles/PMC9312954/ , https://pmc.ncbi.nlm.nih.gov/articles/PMC11352600/
- PEDIG ATS23 (Luminopia vs patching, ages 4 to 7): https://clinicaltrials.gov/study/NCT06380517 and protocol https://s3.amazonaws.com/publicfiles.jaeb.org/pedig/protocol/ATS23RCT_Protocol_v1_0_04_30_24.pdf
- PEDIG dichoptic trial ages 8 to 12: https://cdn.clinicaltrials.gov/large-docs/82/NCT06524882/Prot_000.pdf
- Luminopia real-world registry (Cleveland Clinic): https://consultqd.clevelandclinic.org/real-world-evidence-supports-dichoptic-therapy-for-amblyopia and https://www.healio.com/news/optometry/20261116/amblyopia-controlled-for-months-after-stopping-luminopia-in-realworld-study
- Dichoptic mechanism overview (Luminopia 15 percent contrast, six masks): https://eyesoneyecare.com/resources/utilizing-dichoptic-treatment-for-amblyopia/
- Review of binocular technologies: https://dx.doi.org/10.3390/vision5020031

Regulatory and privacy
- FDA De Novo decision summary DEN210005 (Luminopia One): https://www.accessdata.fda.gov/cdrh_docs/reviews/DEN210005.pdf
- FDA 510(k) K243819 (Luminopia One, ages 4 to <13): https://www.accessdata.fda.gov/cdrh_docs/pdf24/K243819.pdf
- 21 CFR 886.5500 Digital therapy device for amblyopia: https://www.law.cornell.edu/cfr/text/21/886.5500
- Federal Register final classification order, 22 Apr 2026: https://www.federalregister.gov/documents/2026/04/22/2026-07861/medical-devices-ophthalmic-devices-classification-of-the-digital-therapy-device-for-amblyopia
- NovaSight CureSight FDA clearance news (Oct 2022): https://cm.healio.com/news/optometry/20221024/novasight-announces-fda-clearance-of-curesight-digital-therapy-for-amblyopia
- FTC COPPA Rule amendments, 22 Apr 2025: https://www.federalregister.gov/documents/2025/04/22/2025-05904/childrens-online-privacy-protection-rule
- UK Age Appropriate Design Code (ICO): https://www.privacylaws.com/media/3093/final-age-appropriate-design-code-of-practice.pdf
- GDPR Article 8 and UK Children's Code summary: https://enactia.com/childrens-data-protection/
- EU MDR software classification (Rule 11, MDCG 2019-11) and IEC 62304 / ISO 14971 / IEC 62366 overview: https://www.dqsglobal.com/en/explore/dqs-knowledge-center/medical-device-software-mdr-certification-guide and https://arithmia.org/insight-medical-device-standards-map.html

Safety context
- Screen time and myopia meta-analysis (BMC Public Health 2024): https://link.springer.com/article/10.1186/s12889-024-19113-5
- Near work and myopia updated meta-analysis: https://pmc.ncbi.nlm.nih.gov/articles/PMC13041198/
- Home acuity testing: Amblyopia Tracker app https://www.ncbi.nlm.nih.gov/pmc/articles/PMC11271332/ ; home screening tools systematic review https://pmc.ncbi.nlm.nih.gov/articles/PMC9951845/ ; remote acuity testing accuracy https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10144009/
