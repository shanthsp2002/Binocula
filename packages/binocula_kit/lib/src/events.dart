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
/// Concrete subclasses are immutable value types whose [toJson] output
/// validates against `events.schema.json#/$defs/<SchemaName>`. Typed classes
/// are added as the features that publish them are built;
/// [CalibrationUpdatedEvent] arrived with F1, the adverse-event and safety
/// pause events with F2. Core-only events are built by the Core directly
/// from maps.
abstract base class KitEvent {
  /// Creates an event of [type].
  const KitEvent(this.type);

  /// Which event this is.
  final EventType type;

  /// The payload in schema form, without the ledger envelope.
  Map<String, Object?> toJson();
}

/// `CalibrationUpdated` (`events.schema.json#/$defs/CalibrationUpdated`):
/// F1 finished a calibration for this device and glasses.
final class CalibrationUpdatedEvent extends KitEvent {
  /// Creates the event.
  const CalibrationUpdatedEvent({
    required this.deviceId,
    required this.glassesModel,
    required this.crosstalkMatrix,
    required this.measuredCrosstalk,
    this.brightnessFraction,
    this.screenSizeConfirmed,
  }) : super(EventType.calibrationUpdated);

  /// Parses the schema form.
  factory CalibrationUpdatedEvent.fromJson(Map<String, Object?> j) =>
      CalibrationUpdatedEvent(
        deviceId: j['deviceId']! as String,
        glassesModel: j['glassesModel']! as String,
        crosstalkMatrix: (j['crosstalkMatrix']! as List<Object?>)
            .map((e) => (e! as num).toDouble())
            .toList(growable: false),
        measuredCrosstalk: (j['measuredCrosstalk']! as num).toDouble(),
        brightnessFraction: (j['brightnessFraction'] as num?)?.toDouble(),
        screenSizeConfirmed: j['screenSizeConfirmed'] as bool?,
      );

  /// Device the calibration is for.
  final String deviceId;

  /// Glasses model identifier.
  final String glassesModel;

  /// Row-major 3x3 compensation matrix.
  final List<double> crosstalkMatrix;

  /// Largest leak fraction measured.
  final double measuredCrosstalk;

  /// Chosen brightness fraction, if set.
  final double? brightnessFraction;

  /// Whether the screen-size check was completed.
  final bool? screenSizeConfirmed;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'deviceId': deviceId,
        'glassesModel': glassesModel,
        'crosstalkMatrix': crosstalkMatrix,
        'measuredCrosstalk': measuredCrosstalk,
        if (brightnessFraction != null)
          'brightnessFraction': brightnessFraction,
        if (screenSizeConfirmed != null)
          'screenSizeConfirmed': screenSizeConfirmed,
      };
}

/// What a subscriber receives: the event the Kernel delivers implements
/// this as well as [KitEvent], so handlers can read the ledger position and
/// time of the event. `seq` is -1 for `AttentionSample`, which is not
/// persisted.
abstract interface class EventEnvelope {
  /// Ledger sequence number, or -1.
  int get seq;

  /// Wall-clock time of the event (ISO 8601 with offset).
  String get tsWall;

  /// The session it belongs to, if any.
  String? get sessionId;

  /// `core` or the publishing feature id.
  String get source;

  /// The payload in schema form.
  Map<String, Object?> get payload;
}

/// `AdverseEventReported`: a parent or clinician reported a symptom.
final class AdverseEventReportedEvent extends KitEvent {
  /// Creates the event.
  const AdverseEventReportedEvent({
    required this.reportId,
    required this.kind,
    required this.severity,
    required this.reportedBy,
    this.duringSession,
    this.note,
  }) : super(EventType.adverseEventReported);

  /// UUID of the report.
  final String reportId;

  /// `doubleVision`, `newEyeTurn`, `headache`, `eyeStrain`, `nausea`,
  /// `acuityChange` or `other`.
  final String kind;

  /// `mild`, `moderate` or `severe`.
  final String severity;

  /// `parent` or `clinician`.
  final String reportedBy;

  /// True if it happened during a session.
  final bool? duringSession;

  /// Free text, at most 1000 characters.
  final String? note;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'reportId': reportId,
        'kind': kind,
        'severity': severity,
        'reportedBy': reportedBy,
        if (duringSession != null) 'duringSession': duringSession,
        if (note != null) 'note': note,
      };
}

/// `SafetyPauseRaised`: a hold on therapy was raised.
final class SafetyPauseRaisedEvent extends KitEvent {
  /// Creates the event.
  const SafetyPauseRaisedEvent({
    required this.pauseId,
    required this.raisedBy,
    required this.reason,
    this.note,
  }) : super(EventType.safetyPauseRaised);

  /// UUID of the pause.
  final String pauseId;

  /// `parent`, `clinician` or `system`.
  final String raisedBy;

  /// `doubleVision`, `newEyeTurn`, `headache`, `eyeStrain`, `acuityDrop`,
  /// `followUpOverdue` or `other`.
  final String reason;

  /// Free text, at most 500 characters.
  final String? note;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'pauseId': pauseId,
        'raisedBy': raisedBy,
        'reason': reason,
        if (note != null) 'note': note,
      };
}

/// `SafetyPauseCleared`: a hold on therapy was cleared.
final class SafetyPauseClearedEvent extends KitEvent {
  /// Creates the event.
  const SafetyPauseClearedEvent({
    required this.pauseId,
    required this.clearedBy,
    this.note,
  }) : super(EventType.safetyPauseCleared);

  /// UUID of the pause.
  final String pauseId;

  /// `parent` or `clinician`.
  final String clearedBy;

  /// Free text, at most 500 characters.
  final String? note;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'pauseId': pauseId,
        'clearedBy': clearedBy,
        if (note != null) 'note': note,
      };
}

/// `PrescriptionUpdated` (`events.schema.json#/$defs/PrescriptionUpdated`):
/// a prescription came into force. Published by the Core for local ones
/// and by the clinician feature (F5) for signed ones; the Core then
/// fetches and verifies the signed document before it changes the dose.
final class PrescriptionUpdatedEvent extends KitEvent {
  /// Creates the event.
  const PrescriptionUpdatedEvent({
    required this.prescriptionId,
    required this.source,
    this.previousPrescriptionId,
  }) : super(EventType.prescriptionUpdated);

  /// The prescription now in force.
  final String prescriptionId;

  /// `local` or `clinician`.
  final String source;

  /// The one it replaces, if any.
  final String? previousPrescriptionId;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'prescriptionId': prescriptionId,
        'source': source,
        if (previousPrescriptionId != null)
          'previousPrescriptionId': previousPrescriptionId,
      };
}

/// `AttentionSample`: what the camera pipeline saw, numbers only. Published
/// at most once a second to the bus (the full-rate stream goes to the dose
/// hook); never persisted.
final class AttentionSampleEvent extends KitEvent {
  /// Creates the event. [gazeX] and [gazeY] are clamped to 0 to 1 in JSON,
  /// since the schema's point lies on the viewport.
  const AttentionSampleEvent({
    required this.facePresent,
    required this.confidence,
    this.gazeX,
    this.gazeY,
    this.gazeOnScreen,
    this.distanceCm,
  }) : super(EventType.attentionSample);

  /// A face is in view.
  final bool facePresent;

  /// 0 to 1.
  final double confidence;

  /// Normalised gaze x, if a gaze model is in force.
  final double? gazeX;

  /// Normalised gaze y.
  final double? gazeY;

  /// Gaze judged on the viewport.
  final bool? gazeOnScreen;

  /// Viewing distance.
  final double? distanceCm;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'facePresent': facePresent,
        if (gazeX != null && gazeY != null)
          'gazePoint': <String, Object?>{
            'x': gazeX!.clamp(0.0, 1.0),
            'y': gazeY!.clamp(0.0, 1.0),
          },
        if (gazeOnScreen != null) 'gazeOnScreen': gazeOnScreen,
        if (distanceCm != null) 'distanceCm': distanceCm,
        'confidence': confidence.clamp(0.0, 1.0),
      };
}
