# Binocula System Design

Version 0.1, 27 December 2026. Status: proposal for review.

Companion document: `docs/amblyopia-app-requirements-research.md` (the evidence base). Requirement IDs from that document (C1 to C9, D1 to D8, A1 to A8, S1 to S7, R1 to R8) are referenced throughout as the traceability anchors.

---

## 0. One-page summary

Binocula is a home dichoptic (two-eye) therapy app for children aged 4 to 12 with amblyopia. It plays children's video so that the weak eye sees the picture at full contrast and the strong eye sees a reduced-contrast, partly masked version. The brain must use both eyes to see the whole picture. Every second of viewing is logged on the device as the only record of dose. A clinician prescribes and supervises; a parent runs the sessions.

The system is built as a **small, stable kernel plus plug-in features**. The kernel (the Core) owns the therapy engine, the dose ledger, storage, security, and the plug-in contract. Everything else, including gaze tracking, rewards, reminders, the clinician portal, home acuity tests, headset mode and games, is a feature package that registers into the Core through a fixed contract and can be added, replaced or removed without touching Core code.

Delivery order is strict: Core first, built and tested to its exit gate; then one feature at a time, each built, tested and fixed to its own exit gate before the next starts.

Platform decision: native iPadOS (Swift, SwiftUI, Metal, AVFoundation) first, with all contracts written platform-neutrally so an Android build can follow against the same specifications and test vectors. Section 3 gives the reasoning and the alternatives.

Quality targets: 60 frames per second at p95 during a 30-minute session, cold start under 2 seconds, app under 60 MB without content, zero loss of logged dose beyond the last second on crash or power loss, no third-party tracking SDKs, all child data encrypted at rest on the device, no personal data leaves the device without a feature the parent explicitly enables.

---

## 1. Goals, principles and non-goals

### 1.1 Product goals

| Goal | Measure |
|---|---|
| Deliver the prescribed dichoptic dose to a child at home | Logged attentive minutes per week vs prescription (A1, A2) |
| Be something a 4 to 7 year old asks to do again | Session completion rate, parent-reported willingness, usability tests with children |
| Give clinicians trustworthy data | 100 percent of dose from device logs; tamper-evident ledger (A1) |
| Be safe to use under supervision | Safety pauses, adverse-event capture, fellow-eye tracking (S1 to S3, S7) |
| Be approvable later | IEC 62304-style traceability from requirement to test from day one (R1, R2) |

### 1.2 Engineering principles

1. **Core is small and boring.** It changes rarely and only through versioned contracts. If a change does not belong to playback, dose, storage, security or the plug-in contract, it is a feature.
2. **Features are leaves.** A feature depends on the Core SDK only. Features never import each other. They talk through typed events and declared capabilities.
3. **Fast by budget, not by hope.** Every module has a numeric performance budget (section 9) enforced by automated tests on real devices.
4. **Local-first.** The app is fully functional offline. Network is a feature, not a requirement.
5. **Privacy by construction.** The Core stores no name, no face, no camera frame. Age is stored as birth month and year only. Anything beyond that is a feature with its own consent flow.
6. **Fun is a feature, not a coat of paint.** The Core ships a calm, friendly, no-reading session shell. Rewards, characters and stories are plug-ins so they can be tested against logged adherence and swapped if they do not help (A6).
7. **Done means tested on a child's device.** Each gate requires device-farm runs on the oldest supported iPad, not only the simulator.

### 1.3 Non-goals for version 1

- Diagnosis or screening of amblyopia. Binocula treats a diagnosed condition under a clinician's prescription (C1).
- Replacing clinic acuity testing (C9 is monitoring only).
- Teenagers as a target group (A8).
- Any efficacy claim before a clinical study (S4, R5).

---

## 2. Scope and delivery phases

| Phase | Deliverable | Depends on | Exit gate |
|---|---|---|---|
| 0 | Specifications: contracts, schemas, shader reference, test vectors | none | Reviewed and frozen at v1.0 of the contract |
| 1 | **Core**: dichoptic playback (anaglyph on iPad), contrast ramp, masks, session shell, dose ledger, local storage, security, plug-in kernel, parent gate | 0 | Core gate (section 11.4) |
| 2 | F1 Display Calibration (anaglyph colour and brightness) | 1 | Feature gate |
| 3 | F2 Parent Home (dashboard, schedule, reminders, adverse-event report) | 1 | Feature gate |
| 4 | F3 Fun Layer (mascot, stickers, streaks, episode framing) | 1 | Feature gate plus adherence A/B readout |
| 5 | F4 Attention and Gaze (camera presence, gaze estimate, fixation blur, attentive-minute counting) | 1, F1 | Feature gate plus accuracy study |
| 6 | F5 Clinician Portal and Sync (prescription, follow-ups, safety pauses, encrypted sync) | 1, F2 | Feature gate plus security review |
| 7 | F6 Home Acuity Check (parent monitoring only) | 1, F2 | Feature gate plus agreement study |
| 8 | F7 Content Library (licensed catalogue, downloads, parental controls) | 1 | Feature gate |
| 9 | F8 Headset Mode (per-eye rendering, IPD gate) | 1, F1 | Feature gate |
| 10 | F9 Binocular Games (ages 7 plus) | 1, F3, F4 | Feature gate plus separate efficacy plan (D6) |

The Core alone (Phase 1) is a usable therapy tool for a supervised pilot: a parent can start a session, the child watches a cartoon dichoptically, dose is logged. That is deliberate: the smallest thing that embodies the mechanism with trial evidence.

---

## 3. Platform decision

### 3.1 The constraints that decide it

- Per-frame video processing at 60 frames per second: contrast scaling, procedural masks, optional blur at a gaze point, anaglyph encoding. This must run on the GPU.
- Front-camera face and gaze tracking at 30 frames per second alongside playback, on-device only.
- A 4 year old's tolerance for lag is zero. Dropped frames and stutter end the session.
- Children's app rules: Apple's Kids Category forbids third-party analytics and advertising SDKs and requires a parental gate. Similar expectations apply under COPPA and the UK Children's Code.
- Every PEDIG dichoptic trial ran on iPads, so the installed base of clinicians is used to prescribing iPad-based therapy.

### 3.2 Options considered

| Option | Rendering | Gaze tracking | Headset mode later | Size and start-up | Verdict |
|---|---|---|---|---|---|
| Native iPadOS (Swift, Metal, AVFoundation, ARKit, Vision) | Best: direct Metal pipeline from decoder to screen | ARKit face tracking gives per-eye gaze on TrueDepth iPads; Vision framework fallback | Via a separate native visionOS or Quest build sharing specs | Smallest, fastest start | **Recommended** |
| Flutter | Video frames are not accessible to Dart fragment shaders; the render engine becomes a native plug-in per platform anyway | Native plug-in per platform | Not supported | Medium | Rejected: two native engines plus a Dart shell |
| Unity | Good: VideoPlayer to RenderTexture plus shaders | AR Foundation face tracking | Excellent: same project targets Quest and Pico | 40 MB plus runtime, slower start, UI forms are weak | Alternative if headset mode becomes Phase 2 instead of Phase 9 |
| Kotlin Multiplatform shared domain, native UI and render per platform | Native per platform | Native per platform | Native per platform | Small | Deferred: adopt for the Android port if the team grows |

### 3.3 Decision

**D1. Build native on iPadOS first.** Swift 6, SwiftUI for shells and parent screens, Metal for the dichoptic pipeline, AVFoundation for decoding, ARKit and Vision for F4, SQLite via GRDB for storage, Swift Package Manager for module boundaries. Minimum target: iPadOS 17 on iPad (9th generation) and newer. Phones are out of scope for therapy (screen too small for the viewing distance), though the parent and clinician features may later ship on iPhone.

**D2. Write every contract platform-neutrally.** Schemas in JSON Schema, the shader algorithm as a documented reference implementation with golden images, the contrast ramp as a pure function with test vectors. An Android build (Kotlin, Vulkan or OpenGL ES, MediaPipe) is then a port against specifications, not a rewrite from memory.

D1 is a two-way door only in the first weeks; it becomes expensive to reverse once the render engine exists. Flag for confirmation before Phase 1 starts.

---

## 4. Architecture overview

### 4.1 Layers

```
+-----------------------------------------------------------------------+
|  Features (leaf packages)                                              |
|  F1 Calibration  F2 Parent Home  F3 Fun  F4 Gaze  F5 Clinician ...     |
+-----------------------------------------------------------------------+
|  BinoculaKit (the plug-in SDK: protocols, events, capabilities, slots)  |
+-----------------------------------------------------------------------+
|  Core                                                                   |
|  Kernel | Therapy Engine | Dichoptic Render | Dose Ledger | Store |     |
|  Security | Scheduler | Session Shell UI | Parent Gate                  |
+-----------------------------------------------------------------------+
|  Platform (iPadOS: Metal, AVFoundation, SQLite, Keychain, Data Prot.)   |
+-----------------------------------------------------------------------+
```

Dependency rules, enforced by Swift Package Manager targets and a CI check:

- Features import BinoculaKit only. Never Core internals, never other features.
- Core imports Platform only. Core never imports a feature.
- BinoculaKit is the only public surface. It is versioned with semantic versioning; features declare the Kit range they support.

### 4.2 How a feature plugs in

A feature is a Swift package exposing one type conforming to `Feature`:

```swift
public protocol Feature {
    static var manifest: FeatureManifest { get }      // id, version, kit range, capabilities needed and provided
    init(context: FeatureContext)                    // scoped storage, settings, logger, event bus handle
    func register(into registry: FeatureRegistry)   // slots, event handlers, render stages, schedulers
    func migrate(from: SchemaVersion?) throws        // its own storage namespace only
}
```

The registry offers exactly these extension points. If a feature needs something not on this list, the Kit gains a new versioned extension point; a feature never reaches around it.

| Extension point | What a feature can do | Example |
|---|---|---|
| **UI slots** | Add a card to Home, a section to Parent Settings, an overlay to the in-session screen, a full-screen flow reachable from a slot | F2 adds the dashboard card; F3 adds the sticker overlay at session end |
| **Event subscriptions** | Receive typed events from the bus (session started, tick, paused, ended, contrast changed, app foregrounded) | F4 listens to session ticks to annotate attention |
| **Event publication** | Publish typed events declared in the Kit | F4 publishes `AttentionSample`; Core's ledger records it |
| **Render stages** | Insert a GPU stage into the dichoptic pipeline at a declared slot (pre-contrast, post-mask, pre-encode) with a uniforms struct and a performance budget | F4 inserts the fixation blur stage |
| **Dose policy hooks** | Provide a signal the Dose Ledger uses to classify a second as attentive or not | F4 provides presence and gaze-on-screen |
| **Content providers** | Supply playable items (local file, downloaded, streaming) through a uniform interface | F7 provides the licensed library |
| **Display modes** | Provide a stereo output encoder (anaglyph is in Core; others are features) | F8 provides per-eye headset output |
| **Schedulers** | Register background tasks and notifications through the Core scheduler | F2 schedules reminders |
| **Capabilities** | Declare provided capabilities others may query (presence, gaze, sync, clinician prescription) | F5 provides `Prescription`; Core falls back to a parent-entered local prescription when absent |
| **Data export** | Contribute to the encrypted export bundle | F5 ships ledger segments to the portal |

Features never get: raw camera frames outside their own process boundary, write access to the ledger (they only publish events), access to another feature's storage namespace, or network access unless the manifest declares it and the parent has consented in that feature's own flow.

### 4.3 Feature isolation and failure

- Each feature runs behind a **feature flag** stored in Core settings, default off until its gate is passed.
- A feature that throws during `register` or `migrate` is disabled for that launch, logged, and the Core continues. A therapy session must never fail because a plug-in failed.
- Render stages declare a GPU time budget. If a stage exceeds its budget for 60 consecutive frames, the pipeline drops the stage, logs a `StageDropped` event and continues with the Core pipeline. F4's blur degrades to Core masks; the session continues.
- Event handlers run on a dedicated serial queue per feature with a watchdog. A handler over 50 ms is logged; over 500 ms is cancelled.

---

## 5. Core modules in detail

### 5.1 Kernel

Responsibilities: app lifecycle, feature discovery and registration, flag evaluation, dependency injection of `FeatureContext`, the event bus, the capability registry, the UI slot registry, crash recovery.

Design notes:

- Event bus is typed, in-process, synchronous publish with asynchronous per-subscriber delivery. Events are value types conforming to `Codable` so the ledger can persist them.
- Capability registry is a dictionary from capability identifier to provider, with Core defaults where a fallback makes sense (local prescription, no-op presence).
- Crash recovery: on launch the Kernel checks for an open session record in the ledger and offers to resume (section 5.4).

### 5.2 Therapy Engine

The Therapy Engine turns a prescription and the current contrast state into a session plan, drives playback, and emits the ticks that the Dose Ledger records.

**Prescription** (Core type; may be provided by F5 or entered locally behind the parent gate; C5):

```json
{
  "dailyMinutes": 60,
  "daysPerWeek": 6,
  "courseWeeks": 12,
  "minBlockMinutes": 15,
  "maxBlockMinutes": 30,
  "contrastPolicy": { "type": "ramp", "startPercent": 20, "stepUpPercent": 5, "stepDownPercent": 5, "qualifyingMinutes": 15, "maxPercent": 100 },
  "maskPolicy": { "coverageFraction": 0.25, "rotationSeconds": 30, "styles": ["blobs", "bars", "patches"] },
  "clinicianLocked": false,
  "startDate": "2027-01-10",
  "followUps": ["2027-02-07", "2027-04-04"]
}
```

**Contrast ramp** (D3). A pure function `nextContrast(state, yesterdaySummary, policy) -> state` evaluated once per calendar day at first session start. Defaults mirror the PEDIG Dig Rush rule adapted to passive video: fellow-eye contrast changes only if the previous day had at least `qualifyingMinutes` of attentive viewing; it rises by `stepUpPercent` on a qualifying day with no difficulty report and falls by `stepDownPercent` after a parent-reported difficulty or a clinician instruction. Clamped to `[startPercent, maxPercent]`. The policy type `fixed` is also supported because Luminopia appears to hold a constant level. **Which policy is clinically better is an open question** and is a clinician setting, never an app-side assumption.

**Session plan.** A session is one block between `minBlockMinutes` and `maxBlockMinutes` (A3). The engine proposes a block length from the remaining daily minutes; the parent confirms. The child never sees minutes, only a progress ring that fills.

**Playback states:** `idle -> preparing -> playing <-> paused -> ending -> ended`, with `interrupted` for background, phone call, low power, or a safety pause. Each transition emits an event with a monotonic timestamp and the wall clock.

**Ticks.** Once per second during `playing`, the engine emits `SessionTick { sessionId, seq, monotonicMs, contrastPercent, maskId, playbackPositionMs, attentive: Bool? }`. `attentive` is `nil` in the Core (no presence sensor), and the Dose Ledger treats `nil` as attentive. F4 later fills it.

### 5.3 Dichoptic Render Engine

The engine takes decoded video frames and produces the screen image.

**Pipeline (Metal, one render pass with a small chain of compute or fragment stages):**

1. **Acquire**: `AVPlayerItemVideoOutput` hands a `CVPixelBuffer`; it is wrapped as a Metal texture with zero copy via `CVMetalTextureCache`.
2. **Luma and contrast**: compute the fellow-eye image as `mix(meanGray, src, contrastPercent/100)` where `meanGray` is the frame's running mean luminance (so reducing contrast does not darken the picture). The amblyopic eye receives `src` unchanged.
3. **Mask**: a procedural, seeded mask texture `M` in `[0,1]` covering `coverageFraction` of the area in soft-edged shapes. Amblyopic eye shows `src` where `M < 0.5` and a neutral grey where `M >= 0.5`; fellow eye shows the complement. Each eye alone has holes; together the picture is complete (D1, D2). Mask seed changes every `rotationSeconds` with a half-second cross-fade (D4).
4. **Feature stages** (slot `post-mask`): for example F4's fixation blur on the fellow-eye image.
5. **Encode**: the display mode turns the two eye images into one output. Core ships **anaglyph**: `out.r = fellowOrAmblyopic.r`, `out.g,b = other eye`, selected by which eye is amblyopic, multiplied by a per-device 3x3 calibration matrix from F1 (identity until F1 is present) (D7). F8 adds per-eye headset output.
6. **Present** at the display's native refresh rate with triple buffering.

**Reference implementation and golden images.** The algorithm is specified in `Specs/render/` with a CPU reference in Swift (slow but exact) and 24 golden input and output image pairs. The Metal pipeline must match the reference within a per-channel tolerance of 2 out of 255 on all golden pairs. This is the test that lets an Android port prove equivalence later.

**Performance budget:** total GPU time per frame under 6 ms on iPad (9th generation) at 1080p; CPU under 2 ms per frame on the render thread. Measured by `MTLCounterSampleBuffer` and XCTest performance tests on device.

### 5.4 Dose Ledger

The ledger is the clinical record of what the child actually did (A1, A2). It is append-only and tamper-evident.

- **Storage:** SQLite table `ledger_events(seq INTEGER PRIMARY KEY, session_id, ts_wall, ts_mono, type, payload BLOB, prev_hash BLOB, hash BLOB)`. `hash = SHA-256(prev_hash || seq || ts_mono || type || payload)`. The chain head is also stored in the Keychain so deleting the database is detectable.
- **Write path:** ticks are batched and written every second in one transaction with `synchronous=FULL`. On crash or power loss at most the last second of dose is lost. Verified by a kill-test in CI (section 11).
- **Derived views:** materialised daily summaries (`attentive_seconds`, `elapsed_seconds`, `pauses`, `blocks`, `contrast_min`, `contrast_max`) recomputed from events, never written by features.
- **Dose definition:** `attentive_seconds` counts ticks where `attentive != false` while in `playing`. Elapsed and paused seconds are kept separately so the clinician sees both, as the 2025 Cochrane review asks (A2).
- **Retention:** ledger is kept for the course plus 12 months by default (C7), then compacted to summaries unless F5 has synced it.

### 5.5 Store

- SQLite via GRDB with WAL mode. One database file under iOS Data Protection class `complete` so it is unreadable while the device is locked.
- Namespaces: `core_*` tables owned by Core; each feature gets `f_<id>_*` tables and a key-value settings namespace; migrations are per namespace and versioned in the feature manifest.
- No ORM magic in Core: explicit SQL in a repository layer with unit tests against an in-memory database.

### 5.6 Security

- **Parent gate:** a 4 to 6 digit PIN with Face ID or Touch ID as a convenience, required for settings, prescription, exports and any feature that leaves the device. Lockout after 5 failures for 5 minutes. Apple Kids Category requires an adult gate; this satisfies it (R3).
- **Keys:** a per-install symmetric key in the Secure Enclave-backed Keychain, used for the ledger hash chain seed and for encrypting exports. Nothing is derived from the PIN alone.
- **Data minimisation:** child profile is `nickname`, `avatar`, `birthMonth`, `birthYear`, `amblyopicEye`. No surname, photo, address or school. The clinician holds identity on their side; the app and the portal link through an opaque pairing code (R3, R4).
- **Camera:** F4 processes frames in memory and discards them; no frame is written to disk or sent anywhere. The Core enforces this by not giving features a file handle for image data and by code review checklists in the feature gate.
- **No third-party SDKs** for analytics, crash reporting or ads in the child-facing app. Crash reports go through Apple's own system. The Kernel keeps a local diagnostic log the parent can export.
- **Transport:** TLS 1.3 with certificate pinning in F5 only. The Core has no network code.
- **Threat model** is kept in `docs/design/threat-model.md` and updated at each feature gate.

### 5.7 Scheduler

A thin Core service wrapping `BGTaskScheduler` and `UNUserNotificationCenter`. Features request slots and notification templates; the Core enforces quiet hours and a daily cap so no feature can spam a family. Reminders themselves are F2.

### 5.8 Session Shell UI (child-facing, Core)

The Core ships a minimal, friendly shell so the therapy works without any feature:

- **Start screen:** big "Play" character button, the child's avatar, today's progress ring. No text a pre-reader must read; all actions have icons and spoken prompts.
- **Pre-flight checklist (parent):** glasses on, red/blue glasses on, screen distance illustration, brightness check. One tap each.
- **In session:** full-screen video, a thin progress ring, a large pause button, nothing else. Volume and brightness locked to a calibrated range during playback.
- **End:** a cheerful "all done" moment and a return to the parent. F3 extends this with stickers and streaks.
- **Interruptions:** on background or lock, playback pauses, the ledger closes the block cleanly; on return within 10 minutes, the session resumes; otherwise it ends and the remainder is offered as a new block.

Design rules: touch targets at least 64 pt, animations under 300 ms, no dark patterns, no countdown that makes the child feel rushed, pause always available (UK Children's Code, R3).

### 5.9 Content Provider interface (Core) and local content

Core defines `ContentItem { id, title, durationMs, ageBand, source }` and `ContentSource` for local files (the parent's own videos imported through the Files picker) so Phase 1 works without a library. Licensed catalogue, downloads and streaming are F7. Decoding is always through `AVPlayer` so DRM-protected items can be supported later without changing the render engine.

---

## 6. Feature packages

Each feature lists its purpose, requirement anchors, extension points used, data it owns, and its exit gate additions. All features inherit the generic feature gate in section 11.5.

### F1 Display Calibration
- **Purpose:** make sure the strong eye cannot see the weak eye's channel through the coloured filter (D7).
- **Anchors:** D1, D7.
- **Extension points:** Parent Settings slot; writes a `CalibrationMatrix` capability consumed by the Core encoder.
- **Method:** parent holds the glasses to the camera or confirms the glasses model; the app shows pure-channel test patches and asks the parent, looking through each filter, which patches are invisible; derives a 3x3 crosstalk-compensation matrix and a brightness ceiling. Stored per device plus glasses model.
- **Gate additions:** measured crosstalk under 5 percent on 3 reference glasses and 3 iPad models.

### F2 Parent Home
- **Purpose:** dashboard, schedule, reminders, adverse-event reporting, follow-up tracking (A4, A5, S2, C6).
- **Extension points:** Home card, Parent Settings section, Scheduler, events `AdverseEventReported`, `FollowUpOverdue`.
- **Behaviour:** weekly bars of attentive minutes vs target; next follow-up date; one-tap report for double vision, new eye turn, headache, which raises a `SafetyPause` the Core honours until a parent (or F5 clinician) clears it; reminders at a chosen time with the Core daily cap.
- **Gate additions:** every figure on the dashboard is reproduced from ledger events by an independent test.

### F3 Fun Layer
- **Purpose:** make children want to come back without pressuring them (A6, principle 6).
- **Extension points:** in-session overlay (subtle companion character reacting at milestones), end-of-session slot (sticker, streak), Home slot (sticker book).
- **Rules:** rewards are for showing up and finishing a block, never for watching longer than prescribed; no loss-aversion mechanics (no streak-breaking shame); no purchases.
- **Gate additions:** feature-flag A/B against logged adherence across at least 40 families for 4 weeks before default-on; the research shows gamification cannot be assumed to help.

### F4 Attention and Gaze
- **Purpose:** count only attentive seconds and blur the strong eye at the fixation point (A2, D5).
- **Extension points:** dose policy hook (`attentive`), render stage `post-mask` (fixation blur on fellow-eye image), event `AttentionSample`.
- **Method:** ARKit face tracking where TrueDepth is present (per-eye transform and `lookAtPoint`), Vision face landmarks elsewhere for presence and coarse gaze. A 20-second calibration mini-game at session start (follow the butterfly) fits a per-session mapping from gaze vector to screen point. Expected accuracy 2 to 4 degrees, enough for a central blur radius of about 5 degrees. Frames are processed in memory and dropped.
- **Degradation:** if tracking confidence is low for 5 seconds, the stage disables itself, `attentive` falls back to presence only, and the Core masks carry the therapy.
- **Gate additions:** accuracy study on at least 20 children with ground-truth targets; GPU stage under 2 ms; camera pipeline under 15 percent of one CPU core; no measurable frame drops in the playback pipeline.

### F5 Clinician Portal and Sync
- **Purpose:** prescription, follow-up schedule, safety alerts, encrypted sync of ledger summaries and events (C1, C5, C6, S1, S3, S7, R4).
- **Extension points:** capability `Prescription`, `SafetyPause` source, data export, Parent Settings pairing flow, Scheduler for background sync.
- **Design:** a separate web application and API; the app pairs with a one-time code shown by the clinician. Sync pushes signed ledger segments (hash chain verified server-side). Pull delivers prescriptions and follow-up dates, signed by the clinician's key. Parent consent is captured in the pairing flow and is revocable.
- **Gate additions:** external security review; threat model update; chain verification tests; audit log on the portal.

### F6 Home Acuity Check
- **Purpose:** interim monitoring between visits, labelled monitoring only (C9, S1).
- **Method:** a matched-distance letter or symbol test with the parent as proctor; results stored and shown with a clear "not a clinic test" label; 2-line drop in either eye raises a flag to F2 and F5.
- **Gate additions:** agreement study against clinic acuity; honest reporting of limits.

### F7 Content Library
- **Purpose:** a large, age-appropriate video catalogue, because content availability drove adherence (D2, D8).
- **Extension points:** Content Provider; Home slot (pick a show); downloads for offline play.
- **Notes:** licensing is a business workstream; the technical design supports DRM-protected HLS via `AVPlayer` with FairPlay so the render engine is unchanged.

### F8 Headset Mode
- **Purpose:** per-eye rendering on a supported headset for children whose IPD fits (D1, S6).
- **Extension points:** Display Mode; a hardware gate reading IPD and refusing below the validated minimum.
- **Notes:** likely a separate app target (visionOS or Quest) consuming the same Core specifications; this is where the Unity alternative would be revisited.

### F9 Binocular Games
- **Purpose:** an optional active mode for ages 7 and up (D6).
- **Rules:** unwinnable monocularly by construction (critical elements only visible to the amblyopic eye at full contrast; the fellow eye sees the rest at reduced contrast); same contrast ramp; separate efficacy plan because engaging games have still failed in trials.

---

## 7. Data model (Core)

```
child_profile(id, nickname, avatar, birth_month, birth_year, amblyopic_eye, created_at)
prescription(id, child_id, json, source {local|clinician}, signed_by, valid_from, valid_to)
contrast_state(child_id, date, fellow_contrast_percent, reason)
session(id, child_id, started_at, ended_at, planned_minutes, display_mode, content_id, end_reason)
ledger_events(seq, session_id, ts_wall, ts_mono, type, payload, prev_hash, hash)
daily_summary(child_id, date, attentive_seconds, elapsed_seconds, paused_seconds, blocks, contrast_min, contrast_max, computed_at)
safety_pause(id, child_id, raised_by, reason, raised_at, cleared_by, cleared_at)
settings(namespace, key, value)
feature_state(feature_id, enabled, version, last_error)
```

Event types in v1 of the Kit: `SessionStarted`, `SessionTick`, `SessionPaused`, `SessionResumed`, `SessionEnded`, `ContrastChanged`, `MaskRotated`, `StageDropped`, `SafetyPauseRaised`, `SafetyPauseCleared`, `AdverseEventReported`, `AttentionSample`, `CalibrationUpdated`, `PrescriptionUpdated`, `AppForegrounded`, `AppBackgrounded`.

All schemas live in `Specs/schemas/*.json` and are validated in tests on both encode and decode.

---

## 8. Kid-facing experience principles

1. **One thing on screen.** Start, watch, done. Everything else is behind the parent gate.
2. **No reading required.** Icons plus short spoken prompts in the family's language.
3. **Short blocks by default.** 15 to 25 minutes for ages 4 to 6, up to 30 for older children; the parent chooses (A3).
4. **The child controls pause.** Always, instantly, with no penalty. Pauses are logged, not punished.
5. **Companion, not coach.** The F3 character is happy to see the child, celebrates finishing, and never nags.
6. **Their shows.** Content choice is the single biggest lever; the picker is the first thing the child sees after Play.
7. **Calm visuals.** No flashing, no loud sounds, brightness within the calibrated band; respect Reduce Motion.
8. **Fairness to attention.** If the child looks away, nothing bad happens on screen; the engine simply stops counting until they look back (F4).

---

## 9. Performance, size and reliability budgets

| Metric | Budget | How measured |
|---|---|---|
| Frame rate during playback | 60 fps, p95 frame time under 16.7 ms, zero hitches over 100 ms in a 30-minute run | XCTest performance on iPad 9th gen and current iPad, MetricKit in the field |
| GPU time per frame | Core pipeline under 6 ms; each feature stage declares its own budget (F4 blur under 2 ms) | Metal counters |
| Cold start to Home | under 2.0 s on iPad 9th gen | XCTest launch metric |
| Tap to video playing | under 1.5 s for local content | Instrumented |
| Memory | under 250 MB during playback; no growth over a 30-minute session beyond 10 MB | Instruments, CI leak test |
| App size | under 60 MB download without content | App Thinning report |
| Battery | a 30-minute session uses under 12 percent on iPad 9th gen with F4 off, under 18 percent with F4 on | Device test |
| Ledger durability | at most 1 second of dose lost on crash or power loss | Kill test in CI |
| Crash-free sessions | 99.8 percent | MetricKit |
| Offline | 100 percent of therapy functions without network | Airplane-mode test suite |

Rules that protect the budgets: no feature may do work on the render thread; features run on their own queues; the Kernel watchdog logs and cancels slow handlers; the pipeline drops over-budget stages rather than the frame rate.

---

## 10. Repository layout

```
Binocula/
  docs/                      research, design, threat model, decision log (ADRs), gate reports
  Specs/
    schemas/                 JSON Schema for every persisted or exchanged type
    render/                  algorithm spec, CPU reference implementation, golden images
    contrast/                ramp spec and test vectors
    kit/                     BinoculaKit contract versions and change log
  Packages/
    BinoculaCore/            Kernel, TherapyEngine, Ledger, Store, Security, Scheduler
    BinoculaRender/          Metal pipeline, display modes (anaglyph)
    BinoculaKit/             public plug-in SDK
    Features/
      F1Calibration/  F2ParentHome/  F3Fun/  F4Gaze/  F5Clinician/  F6Acuity/  F7Content/  F8Headset/  F9Games/
  App/
    Binocula/                iPad app target: composition root, feature flag table, assets
  Tools/
    golden/                  golden image generation and diff
    killtest/                ledger durability harness
    lint-deps/               dependency rule checker
  .github/workflows/         CI
```

Each package has its own tests and can be built alone. The App target is the only place that lists which features are compiled in.

---

## 11. Testing and quality strategy

### 11.1 Test pyramid per module

| Level | Core | Features |
|---|---|---|
| Unit | Pure functions (ramp, dose classification, hash chain, schedulers) at 90 percent line coverage minimum, 100 percent on ramp and ledger | 85 percent minimum, 100 percent on anything that feeds the ledger |
| Contract | Every Kit protocol has a conformance test suite a feature must pass | Run in the feature's CI |
| Golden | Render output vs CPU reference within tolerance on 24 pairs, 3 devices | Each render stage adds golden pairs |
| Integration | Session from start to end with a synthetic 30-minute video; ledger reconciles to the second | Feature plus Core in the App target with only that feature enabled |
| Performance | Budgets in section 9 on real devices in CI (device lab or a self-hosted runner with attached iPads) | Stage budgets |
| Durability | Kill app at random points, pull power on a device via a smart plug harness, verify ledger | Same harness with feature enabled |
| Security | Static analysis, dependency audit, data-at-rest check (database unreadable when locked), parent-gate bypass attempts | Threat model delta per feature |
| Accessibility | VoiceOver labels, Dynamic Type on parent screens, Reduce Motion honoured, contrast checks (R6) | Same |
| Usability | Moderated sessions with 5 to 8 children per round and their parents, with consent; tasks: start a session, pause, finish; success and delight observed, not asked | Repeated for each child-facing feature |
| Clinical sanity | Review of defaults and copy by a paediatric ophthalmologist or orthoptist before each gate | Same |

### 11.2 Fixing policy

A gate is not passed with known defects open at severity 1 (safety, data loss, therapy not delivered as prescribed) or severity 2 (lag, crash, wrong figures). Severity 3 (cosmetic) may be deferred with a ticket. No feature starts until the previous gate report is signed off in `docs/gates/`.

### 11.3 Continuous integration

On every pull request: build all packages, unit and contract tests, dependency-rule lint, schema validation, golden tests on a simulator with tolerance relaxed to 4 of 255 (the strict run happens nightly on devices). Nightly: device performance, durability and battery suites. Weekly: full accessibility and security scans.

### 11.4 Core exit gate (Phase 1)

- All Core unit, contract, golden, integration, durability and security suites green on 3 iPad models.
- Performance budgets met on iPad (9th generation).
- Two-week internal dogfood: at least 10 adults complete 20 sessions each with imported content; zero severity 1 or 2 defects open.
- One usability round with children (non-clinical, consented) on the session shell.
- Clinician review of the prescription defaults, contrast ramp, mask parameters and copy.
- Threat model v1 reviewed. Decision log updated. Gate report signed.

### 11.5 Generic feature exit gate

- Feature tests at the coverage floors; Kit conformance suite green.
- Core suites still green with the feature enabled (no regression in frame time, memory, start-up).
- Feature flag defaults to on only after the gate; kill-switch tested.
- Threat model delta reviewed; privacy review for any new data.
- Usability round if the feature touches the child; clinician review if it touches dose, safety or prescription.
- Gate report in `docs/gates/F<n>.md`.

---

## 12. Regulatory posture during development

Binocula is being built as a future Class II (US) and Class IIa (EU) software medical device (R1, R2). That does not slow the first phases if a few habits start on day one:

- **Requirement IDs on everything.** Each story cites the research anchor (C, D, A, S, R) and each test cites the story. This is the traceability IEC 62304 asks for.
- **Risk register** (ISO 14971 style) in `docs/design/risk-register.md`, started with: wrong eye configured, contrast ramp too aggressive, fellow-eye acuity loss unnoticed, diplopia unreported, dose over-counted, data breach, child distress. Each risk has a control that maps to a module.
- **Decision log** as ADRs in `docs/adr/`.
- **Usability engineering file** (IEC 62366-1): the usability rounds above, documented.
- **No efficacy claims** in app copy or store listing until a study exists (S4).

---

## 13. Risks and open decisions

| Item | Risk or question | Plan |
|---|---|---|
| D1 platform | Choosing iPad excludes Android families in the first year | Confirm with the owner; Specs are platform-neutral so a Kotlin port is a known quantity |
| Contrast policy | Ramp vs fixed has no settled evidence | Clinician-set; default to ramp with conservative steps; log everything so a study can compare |
| Mask coverage | 25 percent coverage and 30-second rotation are informed guesses from secondary descriptions | Tune with an orthoptist; make it a prescription parameter |
| Anaglyph crosstalk | Cheap glasses vary; leaked contrast weakens therapy | F1 calibration; ship a recommended glasses model |
| Gaze accuracy | Tablet cameras give degrees, not pixels | Central blur sized to tolerance; graceful fallback to masks |
| Content | Children watch what they love; without a library adherence will suffer | Local import in Core; licensing workstream starts in parallel with Phase 1 |
| Clinical partner | A pilot needs a clinic | Begin outreach during Phase 1 |
| Team size | Native plus later Android doubles UI work | Keep UI thin; invest in Specs and test vectors |

---

## 14. Immediate next steps

1. Confirm decision D1 (iPadOS native first).
2. Phase 0: write `Specs/` (schemas, render spec with golden images, ramp test vectors, Kit v1.0 contract).
3. Scaffold the repository layout in section 10 with empty packages, CI and the dependency-rule linter.
4. Build the Core in this order: Store and Security, Dose Ledger with kill test, Therapy Engine with ramp tests, Render Engine with golden tests, Session Shell, Kernel and Kit.
5. Run the Core gate. Only then start F1.
