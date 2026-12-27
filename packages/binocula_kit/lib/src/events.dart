/// Event identifiers and the base event type carried on the Kit event bus.
///
/// Each [EventType] corresponds to one payload definition in
/// `Specs/schemas/events.schema.json`. Phase 1 adds one typed value class per
/// event with `toJson` and `fromJson` validated against that schema; Phase 0
/// fixes the identifiers and the envelope so manifests and stubs compile.
library;

/// Every event type in Kit 1.0, in the order of `events.schema.json`.
enum EventType {
  /// A therapy block began.
  sessionStarted,

  /// One second of playback elapsed; the unit of dose.
  sessionTick,

  /// Playback paused.
  sessionPaused,

  /// Playback resumed.
  sessionResumed,

  /// The block ended.
  sessionEnded,

  /// The fellow-eye contrast in force changed.
  contrastChanged,

  /// The mask seed or style rotated.
  maskRotated,

  /// Pixels-per-degree or viewing distance changed.
  geometryChanged,

  /// A catalogue stage was dropped by the engine.
  stageDropped,

  /// The native engine reported an error.
  engineError,

  /// A hold on therapy was raised.
  safetyPauseRaised,

  /// A hold on therapy was cleared.
  safetyPauseCleared,

  /// A parent or clinician reported an adverse event.
  adverseEventReported,

  /// An attention or gaze sample from feature F4.
  attentionSample,

  /// Display calibration changed (feature F1).
  calibrationUpdated,

  /// A new prescription came into force.
  prescriptionUpdated,

  /// The app came to the foreground.
  appForegrounded,

  /// The app went to the background.
  appBackgrounded,
}

/// Maps between [EventType] values and the schema's string names
/// (`SessionStarted`, `SessionTick`, ...).
extension EventTypeName on EventType {
  /// The schema name: the enum name with a capitalised first letter.
  String get schemaName => name[0].toUpperCase() + name.substring(1);

  /// Parses a schema name; throws [ArgumentError] if unknown.
  static EventType parse(String schemaName) => EventType.values.firstWhere(
        (e) => e.schemaName == schemaName,
        orElse: () => throw ArgumentError.value(
            schemaName, 'schemaName', 'unknown event type'),
      );
}

/// Base type of every event on the bus.
///
/// Concrete subclasses (Phase 1) are immutable value types whose [toJson]
/// output validates against `events.schema.json#/$defs/<SchemaName>`.
abstract base class KitEvent {
  /// Creates an event of [type].
  const KitEvent(this.type);

  /// Which event this is.
  final EventType type;

  /// The payload in schema form, without the ledger envelope.
  Map<String, Object?> toJson();
}
