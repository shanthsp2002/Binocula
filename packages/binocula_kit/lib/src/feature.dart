/// The plug-in interface and the types a feature receives from the Core.
///
/// Phase 0 defines the shapes with documentation; the Core's implementations
/// and the concrete registry arrive in Phase 1. Nothing here may depend on
/// Flutter or on `binocula_core`.
library;

import 'capabilities.dart';
import 'content.dart';
import 'display_mode.dart';
import 'events.dart';
import 'export.dart';
import 'scheduler.dart';
import 'sensors.dart';
import 'stages.dart';

/// A plug-in. Exactly one class per feature package implements this.
///
/// Lifecycle (KIT-1.0.md section 3): manifest validation, flag check,
/// [migrate], [register], capability resolution, then normal operation, then
/// [dispose] on shutdown or kill-switch. A throw in [migrate] or [register]
/// disables this feature only; the therapy session is never affected.
abstract interface class Feature {
  /// Static description of the feature. Must validate against
  /// `Specs/schemas/feature_manifest.schema.json`.
  FeatureManifest get manifest;

  /// Bring this feature's own storage namespace from [from] (null on first
  /// install) to [FeatureManifest.schemaVersion]. Must be idempotent.
  Future<void> migrate(int? from, FeatureStore store);

  /// Attach to extension points. May only use what [manifest] declares.
  void register(FeatureRegistry registry, FeatureContext context);

  /// Release every subscription and resource.
  Future<void> dispose();
}

/// The fixed set of ways a feature may extend the app (KIT-1.0.md section 4).
///
/// The names match `feature_manifest.schema.json#/properties/extensionPoints`.
enum ExtensionPoint {
  /// A card on the Home screen behind the parent gate.
  uiSlotHome,

  /// A section in Parent Settings.
  uiSlotParentSettings,

  /// A non-interactive overlay above the video during a session.
  uiSlotInSession,

  /// A panel on the end-of-block screen shown to the child.
  uiSlotSessionEnd,

  /// A full-screen flow reachable only from this feature's own slots.
  uiFlow,

  /// Receive events listed in the manifest's `subscribes`.
  eventSubscribe,

  /// Publish events listed in the manifest's `publishes`.
  eventPublish,

  /// Enable and parameterise catalogue GPU stages.
  stageHandle,

  /// Provide the attention signal folded into each session tick.
  dosePolicyHook,

  /// Provide measured viewing distance.
  geometryProvider,

  /// Supply playable content items.
  contentProvider,

  /// Register a new display encoder.
  displayMode,

  /// Use notifications and background tasks through the Core scheduler.
  scheduler,

  /// Register an implementation of a [Capability].
  capabilityProvider,

  /// Contribute to the encrypted export bundle.
  dataExport,
}

/// What a feature declares about itself. Mirrors
/// `Specs/schemas/feature_manifest.schema.json`; the Kernel validates the JSON
/// form against that schema at startup.
final class FeatureManifest {
  /// Creates a manifest. All collections are copied and made unmodifiable.
  FeatureManifest({
    required this.id,
    required this.version,
    required this.kitRange,
    required this.displayName,
    required this.extensionPoints,
    required this.publishes,
    required this.subscribes,
    required this.capabilitiesProvided,
    required this.capabilitiesRequired,
    required this.declaresNetwork,
    required this.declaresCamera,
    required this.storesPersonalData,
    required this.childFacing,
    this.description = '',
    this.stages = const <StageId>{},
    String? storageNamespace,
    this.schemaVersion = 0,
  }) : storageNamespace = storageNamespace ?? 'f_$id';

  /// Lower-case identifier, e.g. `f4_gaze`. Also the default storage prefix.
  final String id;

  /// Semantic version of the feature package.
  final String version;

  /// Kit range the feature supports, e.g. `^1.0.0`.
  final String kitRange;

  /// Human-readable name shown in Parent Settings.
  final String displayName;

  /// One or two sentences for Parent Settings and gate reports.
  final String description;

  /// Extension points the feature will use. Using an undeclared one disables
  /// the feature.
  final Set<ExtensionPoint> extensionPoints;

  /// Event types the feature may publish.
  final Set<EventType> publishes;

  /// Event types the feature will subscribe to.
  final Set<EventType> subscribes;

  /// Catalogue stages the feature may enable.
  final Set<StageId> stages;

  /// Capabilities the feature implements.
  final Set<Capability> capabilitiesProvided;

  /// Capabilities the feature needs from Core or other features.
  final Set<Capability> capabilitiesRequired;

  /// True if the feature uses the network (and captures consent itself).
  final bool declaresNetwork;

  /// True if the feature uses the camera plugin.
  final bool declaresCamera;

  /// True if the feature stores anything about the child beyond the Core
  /// profile fields; triggers a privacy review at its gate.
  final bool storesPersonalData;

  /// True if any UI is shown to the child; triggers a usability round.
  final bool childFacing;

  /// Prefix for the feature's tables and settings.
  final String storageNamespace;

  /// Version of the feature's own storage schema, for [Feature.migrate].
  final int schemaVersion;

  /// JSON form matching `feature_manifest.schema.json`.
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'version': version,
        'kitRange': kitRange,
        'displayName': displayName,
        'description': description,
        'extensionPoints': extensionPoints.map((e) => e.name).toList(),
        'publishes': publishes.map((e) => e.schemaName).toList(),
        'subscribes': subscribes.map((e) => e.schemaName).toList(),
        'stages': stages.map((e) => e.name).toList(),
        'capabilitiesProvided':
            capabilitiesProvided.map((e) => e.name).toList(),
        'capabilitiesRequired':
            capabilitiesRequired.map((e) => e.name).toList(),
        'declaresNetwork': declaresNetwork,
        'declaresCamera': declaresCamera,
        'storesPersonalData': storesPersonalData,
        'childFacing': childFacing,
        'storageNamespace': storageNamespace,
        'schemaVersion': schemaVersion,
      };
}

/// Key-value settings and tables under the feature's own namespace.
///
/// The Core implements this over SQLite. A feature never sees another
/// namespace. Phase 1 adds the table API; Phase 0 fixes the key-value shape.
abstract interface class FeatureStore {
  /// Read a string setting, or null if absent.
  Future<String?> get(String key);

  /// Write a string setting.
  Future<void> set(String key, String value);

  /// Remove a setting.
  Future<void> remove(String key);
}

/// Per-feature services handed to [Feature.register].
///
/// Everything here is scoped to the one feature: its store, its logger tag,
/// its flag. The clock is injectable so features are testable without a device.
abstract interface class FeatureContext {
  /// This feature's private storage.
  FeatureStore get store;

  /// Structured local logger tagged with the feature id.
  KitLogger get logger;

  /// Wall and monotonic clocks.
  KitClock get clock;

  /// Publish an event declared in the manifest's `publishes`. The Core
  /// validates the payload against the schema; invalid payloads throw.
  void publish(KitEvent event);

  /// Notifications and background slots. Requires [ExtensionPoint.scheduler];
  /// using it undeclared disables the feature.
  KitScheduler get scheduler;

  /// Read access to the ledger for export or sync. Requires
  /// [ExtensionPoint.dataExport]; using it undeclared disables the feature.
  LedgerExport get ledgerExport;

  /// Small secrets in platform secure storage, namespaced to this feature.
  /// Requires [ExtensionPoint.dataExport] (the only features that hold keys
  /// are those that send data off the device).
  KitSecretStore get secrets;

  /// Degrees-to-pixels conversion for the session on screen. Available to
  /// every feature; null values while no session is playing.
  KitGeometry get geometry;

  /// The active implementation of [capability], cast to [T], or null when
  /// nobody provides it. [capability] must be listed in the manifest's
  /// `capabilitiesRequired`; asking for an undeclared one disables the
  /// feature.
  T? capability<T>(Capability capability);
}

/// Minimal logger surface. Output stays on the device.
abstract interface class KitLogger {
  /// Informational message.
  void info(String message, {Map<String, Object?>? fields});

  /// A problem the feature recovered from.
  void warn(String message, {Map<String, Object?>? fields});

  /// A problem the feature could not recover from.
  void error(String message, {Object? error, StackTrace? stackTrace});
}

/// Injectable clocks.
abstract interface class KitClock {
  /// Wall-clock time with the device's offset.
  DateTime now();

  /// Milliseconds on the monotonic clock since boot.
  int monotonicMs();
}

/// The registry a feature attaches to in [Feature.register].
///
/// Phase 0 declares the methods that correspond to the extension points so
/// feature stubs compile; the Core's implementation and the UI builder types
/// arrive in Phase 1 together with Flutter.
abstract interface class FeatureRegistry {
  /// Subscribe to events of [type]. Requires [ExtensionPoint.eventSubscribe]
  /// and the type listed in the manifest's `subscribes`.
  void on(EventType type, void Function(KitEvent event) handler);

  /// Obtain a handle to a catalogue stage. Requires
  /// [ExtensionPoint.stageHandle] and the stage listed in the manifest.
  StageHandle stage(StageId id);

  /// Register an implementation of [capability]. Requires
  /// [ExtensionPoint.capabilityProvider].
  void provide(Capability capability, Object implementation);

  /// Feed attention samples into the dose: the Core folds them into each
  /// `SessionTick.attentive`. Requires [ExtensionPoint.dosePolicyHook]. The
  /// stream may run at camera rate; nothing is persisted per sample.
  void provideAttention(Stream<AttentionSampleEvent> samples);

  /// Feed measured viewing distance: the Core smooths it over two seconds,
  /// applies it to pixels per degree and publishes `GeometryChanged` when it
  /// moves. Requires [ExtensionPoint.geometryProvider].
  void provideDistance(Stream<DistanceSample> samples);

  /// Offers playable items to the Core's picker (`contentProvider`). The
  /// Core merges every source into one catalogue and drops a source when
  /// its feature is disabled.
  void addContentSource(ContentSource source);

  /// Adds a display mode (`displayMode`). The mode must be one the schemas
  /// name other than `anaglyph`, and only one feature may provide it.
  void addDisplayMode(DisplayModeEncoder encoder);
}
