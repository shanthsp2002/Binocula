# BinoculaKit contract, version 1.0.0

The Kit is the only surface a feature may touch. This document is the contract between the Core (which implements the Kit) and every feature package (which consumes it). It is versioned with semantic versioning: adding an extension point, an event or a capability is a minor release; changing or removing one is a major release. Features declare the Kit range they support in their manifest, and the Kernel refuses to load a feature whose range excludes the running Kit.

Design references: `docs/design/binocula-system-design.md` sections 4.2, 4.3 and 6. Schemas: `Specs/schemas/feature_manifest.schema.json`, `events.schema.json`.

## 1. Vocabulary

| Term | Meaning |
|---|---|
| **Core** | The Dart package `binocula_core`: kernel, therapy engine, geometry, ledger, store, security, scheduler, session shell. Implements the Kit. |
| **Kit** | The Dart package `binocula_kit`: interfaces, value types and event definitions. No implementation, no platform code. |
| **Feature** | A Dart package under `packages/features/` that depends on `binocula_kit` only and exposes one `Feature` implementation. |
| **Kernel** | The part of the Core that discovers, validates, registers, flags and isolates features. |
| **Extension point** | One of the fixed ways a feature may add behaviour (section 4). |
| **Capability** | A named service a feature can provide and another can require, resolved by the Kernel (section 6). |
| **Stage** | A GPU processing step shipped in the native engines; features switch it on and parameterise it (section 7). |

## 2. The Feature interface

```dart
/// A plug-in. Exactly one class per feature package implements this.
abstract interface class Feature {
  /// Static description of the feature. Must validate against
  /// feature_manifest.schema.json; the Kernel validates it at startup.
  FeatureManifest get manifest;

  /// Bring the feature's own storage namespace from [from] (null on first
  /// install) to [manifest.schemaVersion]. Runs before [register]. Must be
  /// idempotent. Throwing disables the feature for this launch.
  Future<void> migrate(int? from, FeatureStore store);

  /// Attach to the extension points. May only use the extension points,
  /// events, stages and capabilities listed in [manifest]; anything else
  /// throws [UndeclaredExtensionError] and disables the feature.
  void register(FeatureRegistry registry, FeatureContext context);

  /// Release resources. Called on app shutdown and when the kill-switch
  /// disables the feature at runtime.
  Future<void> dispose();
}
```

`FeatureContext` gives a feature, and only this feature:

| Member | Purpose |
|---|---|
| `store` | Key-value settings and SQLite tables under its own namespace (`f_<id>_*`). No access to Core tables or other features' namespaces. |
| `logger` | Structured local logging tagged with the feature id. Never leaves the device unless the parent exports diagnostics. |
| `clock` | Wall and monotonic clocks, injectable for tests. |
| `flags` | Read-only view of this feature's flag and the Kit version. |
| `geometry` | Read-only current `DeviceGeometry` and the degrees-to-pixels converter. |
| `ledgerView` | Read-only queries over daily summaries and session index rows. Never raw write access. |
| `scheduler` | Request notifications and background slots within Core caps. |

## 3. Lifecycle

1. The app's composition root lists compiled-in features in a fixed order.
2. The Kernel validates each manifest against the schema and the running Kit version. Invalid or incompatible features are recorded in `feature_state` as disabled with `last_error` and skipped.
3. Flag check: a feature whose flag is off is skipped (default off until its gate passes).
4. `migrate` for each enabled feature, in order. A throw disables that feature only.
5. `register` for each, in order. A throw or an undeclared use disables that feature only.
6. Capability resolution: every `capabilitiesRequired` must be provided by Core or by an enabled feature; otherwise the feature is disabled with `last_error = unmetCapability`.
7. The session shell starts. Therapy is available whether or not any feature loaded.
8. On kill-switch or shutdown: `dispose`, then handlers are detached.

Features never run code before `register` returns, and never on the render thread.

## 4. Extension points

A feature may use only the extension points named in `manifest.extensionPoints`.

| Id | Registry method | What it gives |
|---|---|---|
| `uiSlotHome` | `registry.addHomeCard(builder, priority)` | A card on the Home screen behind the parent gate. |
| `uiSlotParentSettings` | `registry.addSettingsSection(builder, priority)` | A section in Parent Settings. |
| `uiSlotInSession` | `registry.addSessionOverlay(builder)` | A non-interactive overlay above the video. Must not intercept touches except in a declared corner. Budget: no frame may cost more than 2 ms of UI thread. |
| `uiSlotSessionEnd` | `registry.addSessionEndPanel(builder, priority)` | A panel on the end-of-block screen shown to the child. |
| `uiFlow` | `registry.addFlow(routeName, builder)` | A full-screen flow reachable only from one of this feature's own slots. |
| `eventSubscribe` | `registry.on(type, handler)` | Receive events of a type listed in `manifest.subscribes`. The delivered event also implements `EventEnvelope` (ledger `seq`, `tsWall`, `sessionId`, `source`, `payload`). |
| `eventPublish` | `context.publish(event)` | Publish an event listed in `manifest.publishes`. Core validates the payload against the schema before it reaches the bus or ledger. |
| `stageHandle` | `registry.stage(StageId.fixationBlur)` | A handle to enable, disable and parameterise a catalogue stage listed in `manifest.stages`. |
| `dosePolicyHook` | `registry.provideAttention(stream)` | A stream of `AttentionSampleEvent` at camera rate; the Core folds it into each `SessionTick.attentive`, `facePresent`, `gazeOnScreen` and `distanceCm`. Nothing is persisted per sample. |
| `geometryProvider` | `registry.provideDistance(stream)` | A stream of `DistanceSample` (centimetres, confidence, monotonic time); the Core smooths it over two seconds, applies it to pixels per degree and publishes `GeometryChanged` when it moves. Samples under 0.5 confidence are ignored. |
| `contentProvider` | `registry.addContentSource(source)` | Playable items for the picker (Dart: `ContentSource` with `ContentItem`, `ContentLocator`, `AgeBand`). The Core merges every source with its local-import source and drops a disabled feature's source. |
| `displayMode` | `registry.addDisplayMode(encoder)` | A new encoder (section 7.2 of RENDER.md). Dart: `DisplayModeEncoder` (`mode`, `encoderParams(EncoderRequest)` returning the engine's `encoder` object). Only modes the schemas name other than `anaglyph`; one provider per mode; the Core drops a disabled feature's mode and the shell falls back to `anaglyph` when no encoder is served. |
| `scheduler` | `context.scheduler.scheduleDaily(request)`, `cancel(id)` | Daily reminders by local time. The Core refuses times inside quiet hours and requests over the daily cap (`ScheduleResult`). |
| `capabilityProvider` | `registry.provide<Capability>(impl)` | Register an implementation of a capability. |
| `dataExport` | `context.ledgerExport`, `context.secrets` | Read the ledger in segments (`LedgerSegment`) and the Core's daily summaries for export or sync; keep keys and tokens in platform secure storage. Every segment read is logged. |

Not available, by design: raw ledger writes, raw camera frames, other features' storage, network without `declaresNetwork`, platform channels (only `binocula_engine` and `binocula_camera` have them), and anything on the render thread.

## 5. Events

Events are immutable value types defined in the Kit, one per entry of `events.schema.json`. Each has `toJson` and `fromJson` that round-trip exactly to the schema; a Kit test validates every event against the schema.

Who may publish what:

| Event | Publisher |
|---|---|
| `SessionStarted`, `SessionTick`, `SessionPaused`, `SessionResumed`, `SessionEnded`, `ContrastChanged`, `MaskRotated`, `GeometryChanged`, `StageDropped`, `EngineError`, `AppForegrounded`, `AppBackgrounded` | Core only |
| `SafetyPauseRaised`, `SafetyPauseCleared` | Core, and features providing `safetyPauseSource` |
| `AdverseEventReported` | Features with `eventPublish` (F2, F5) |
| `AttentionSample` | Features providing `presence` or `gaze` (F4) |
| `CalibrationUpdated` | Features providing `calibrationMatrix` (F1) |
| `PrescriptionUpdated` | Core, and features providing `prescription` (F5) |

Delivery: publish is synchronous into the Core (validation, ledger write where applicable), delivery to subscribers is asynchronous on each feature's own queue, in publication order per feature. A handler over 50 ms is logged; over 500 ms it is cancelled and counted; three cancellations in a session disable the feature until next launch.

Persistence: every event except `AttentionSample` is written to the ledger (`AttentionSample` is aggregated into the next `SessionTick`).

## 6. Capabilities

| Capability | Interface (summary) | Core default |
|---|---|---|
| `prescription` | `PrescriptionSummary? current; Stream<PrescriptionSummary> changes; Future<void> acknowledge(id)` (Dart: `PrescriptionProvider`; the summary carries dose and follow-up fields only). A feature providing it also implements `PrescriptionSource` (`document(id)`, `publicKeyFor(keyId)`): the Core fetches the full document on `PrescriptionUpdated` and stores it only if its Ed25519 signature verifies. | Local prescription entered behind the parent gate |
| `presence` | `Stream<bool> facePresent` (Dart: `PresenceProvider`) | none: ticks have `attentive = null` |
| `gaze` | `Stream<GazeSample> gazeSamples; double? accuracyDeg` (Dart: `GazeProvider`) | none |
| `distance` | `Stream<DistanceSample> distanceSamples` (Dart: `DistanceProvider`) | profile default distance |
| `calibrationMatrix` | `Matrix3 current; Stream<Matrix3> changes; DisplayCalibration calibration` (Dart: `CalibrationMatrixProvider`) | identity |
| `contentLibrary` | `Future<List<ContentItem>> pick(ContentQuery); Future<bool> isAvailableOffline(id)` on top of `ContentSource` (Dart: `ContentLibrary`) | local file import (`ContentSource` only) |
| `sync` | `Future<SyncResult> syncNow(); bool canSync` (Dart: `SyncProvider`) | none |
| `safetyPauseSource` | may publish `SafetyPauseRaised` / `Cleared` (Dart marker: `SafetyPauseSource`) | parent reports via Core UI |
| `acuityCheck` | `AcuitySummary? latest; Stream<AcuitySummary> results` (Dart: `AcuityCheckProvider`; running a check is the feature's own flow) | none |
| `splitStereoEncoder` | the `DisplayModeEncoder` for `splitStereo` (marker capability so other features can tell the mode is available) | none |

Exactly one provider per capability may be active; a second registration is an error that disables the later feature.

Every feature may read `context.geometry` (`KitGeometry`: `pxPerDeg`, `pxFromDeg`, `changes`) to convert degrees of visual angle to pixels for the session on screen; the values are null between sessions.

A consumer resolves a capability with `context.capability<T>(Capability.x)`, which returns null when nobody provides it. The capability must be listed in the manifest's `capabilitiesRequired`; resolution of an undeclared one disables the feature.

## 7. Stage catalogue (Kit 1.0)

| Stage | Parameters | Budget (tier 1 / tier 2) |
|---|---|---|
| `fixationBlur` | `center` (normalised), `radiusPx`, `sigmaPx`, `featherPx` | 2 ms / dropped if over 4 ms |
| `vignette` | `strength` | 0.5 ms |
| `colorMatrix` | `matrix` (3x3) | 0.5 ms |

A stage handle exposes `enable(params)`, `update(params)` (per frame allowed, cheap) and `disable()`. The engine reports `StageDropped` when a budget is exceeded for 60 consecutive frames; the handle's `isActive` turns false and the feature must cope.

## 8. Isolation guarantees the Core makes to features

- A feature's failure never fails another feature or the therapy session.
- A feature's storage namespace is private and survives the feature being disabled.
- The Kit's value types are immutable and schema-validated.
- Geometry conversions are consistent with `Specs/devices` to within floating-point rounding.
- Clock and scheduler are injectable so features are testable without a device.

## 9. What a feature must guarantee

- Manifest is truthful: every extension point, event, stage and capability used is declared. The dependency lint and the Kernel both enforce this.
- No work on the UI thread during `playing` beyond the 2 ms overlay budget.
- No personal data beyond the Core profile unless `storesPersonalData` is true and a privacy review is on file.
- No network unless `declaresNetwork` is true and consent is captured in the feature's own flow.
- Camera frames, if `declaresCamera`, never leave the native camera plugin; the feature receives numbers only.

## 10. Conformance tests

Every feature package must pass `binocula_kit`'s conformance suite (`package:binocula_kit/testing.dart`):

1. Manifest validates against the schema and names a Kit range containing the current version.
2. `migrate(null)` then `migrate(schemaVersion)` are both idempotent on an in-memory store.
3. `register` uses only declared extension points (the test registry records every call).
4. Every event the feature publishes validates against `events.schema.json`.
5. `dispose` releases every subscription (the test registry counts them).
6. With the feature disabled, a synthetic session runs end to end unaffected (the isolation test).

## 11. Versioning rules

- Kit `1.x`: additive only. New extension points, events, capabilities and stages may appear; nothing existing changes meaning.
- Kit `2.0`: any breaking change. Features for `1.x` are refused by the Kernel, not silently run.
- The Kit version is a constant in `binocula_kit` and in `Specs/kit/VERSION`; a CI check keeps them equal.
