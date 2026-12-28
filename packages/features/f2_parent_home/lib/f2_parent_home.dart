/// Parent Home (f2_parent_home): the parent's dashboard, symptom reporting
/// with safety pauses, and reminders (design section 6, F2; requirements
/// A4, A5, S2, C6).
///
/// What it does:
/// - Listens to `SessionEnded` and keeps per-day adherence totals in its own
///   namespace (`src/adherence.dart`); the dashboard (`src/dashboard.dart`)
///   shows today and the week against the prescription, the streak, the
///   next follow-up and whether adherence is low enough to tell the
///   clinician.
/// - Offers one-tap symptom reports (`src/safety.dart`). Each becomes an
///   `AdverseEventReported`; double vision, a new eye turn, a headache or
///   any severe report also raises a `SafetyPauseRaised` that the Core
///   honours until cleared. The feature provides `safetyPauseSource`.
/// - Keeps the family's reminder time and requests it from the Core
///   scheduler, which enforces quiet hours and caps (`src/reminders.dart`).
/// - Reads the prescription summary through the `prescription` capability.
///
/// The Flutter card (Home slot), settings section and report flow call the
/// methods on [F2ParentHomeFeature]; they live in the app.
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

import 'src/adherence.dart';
import 'src/dashboard.dart';
import 'src/reminders.dart';
import 'src/safety.dart';

export 'src/adherence.dart';
export 'src/dashboard.dart';
export 'src/reminders.dart';
export 'src/safety.dart';

/// Storage schema version: 1 = `day:*`, `pause:*`, `pauses`, `reminder`,
/// `adherence.lastSeq` key-value records.
const int f2SchemaVersion = 1;

/// Generates ids for reports and pauses; the app passes a UUID v4 source.
typedef IdSource = String Function();

/// Entry point of the Parent Home feature.
final class F2ParentHomeFeature implements Feature, SafetyPauseSource {
  /// Creates the feature. [newId] must return RFC 4122 UUIDs (the schemas
  /// require them). Does no work.
  F2ParentHomeFeature({required IdSource newId}) : _newId = newId;

  final IdSource _newId;
  FeatureContext? _context;
  AdherenceBook? _book;
  PauseBook? _pauses;
  Reminders? _reminders;
  PrescriptionProvider? _prescriptions;

  @override
  String get sourceName => 'Parent Home';

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f2_parent_home',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Parent Home',
        description:
            "The parent's dashboard: adherence at a glance, prescription behind the gate, adverse-event reporting, safety pauses and reminders.",
        extensionPoints: {
          ExtensionPoint.uiSlotHome,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.uiFlow,
          ExtensionPoint.eventSubscribe,
          ExtensionPoint.eventPublish,
          ExtensionPoint.scheduler,
          ExtensionPoint.capabilityProvider
        },
        publishes: {
          EventType.adverseEventReported,
          EventType.safetyPauseRaised,
          EventType.safetyPauseCleared
        },
        subscribes: {
          EventType.sessionEnded,
          EventType.safetyPauseRaised,
          EventType.safetyPauseCleared,
          EventType.prescriptionUpdated
        },
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.safetyPauseSource},
        capabilitiesRequired: {Capability.prescription},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: true,
        childFacing: false,
        schemaVersion: f2SchemaVersion,
      );

  /// Version 1 is key-value only; nothing to create.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _context = context;
    _book = AdherenceBook(context.store);
    _pauses = PauseBook(context.store);
    _reminders = Reminders(context.store, context.scheduler);
    _prescriptions =
        context.capability<PrescriptionProvider>(Capability.prescription);
    registry.provide(Capability.safetyPauseSource, this);
    registry.on(EventType.sessionEnded, _onSessionEnded);
    registry.on(EventType.safetyPauseCleared, _onPauseCleared);
    registry.on(EventType.safetyPauseRaised, _onPauseRaised);
    registry.on(EventType.prescriptionUpdated, (_) {});
  }

  /// Re-requests the stored reminder. The app calls it once per launch.
  Future<void> restoreReminders() => _reminders!.restore();

  void _onSessionEnded(KitEvent e) {
    if (e is EventEnvelope) _book!.recordSessionEnded(e as EventEnvelope);
  }

  /// Records a pause another feature raised (F6's acuity alert, a
  /// clinician's hold through F5) so the card lists it too.
  void _onPauseRaised(KitEvent e) {
    if (e is! EventEnvelope) return;
    final env = e as EventEnvelope;
    if (env.source == 'f2_parent_home') return;
    final p = env.payload;
    unawaited(_pauses!.save(KnownPause(
        pauseId: p['pauseId']! as String,
        reportId: null,
        reason: p['reason']! as String,
        raisedBy: p['raisedBy']! as String,
        raisedAt: env.tsWall)));
  }

  void _onPauseCleared(KitEvent e) {
    if (e is! EventEnvelope) return;
    final env = e as EventEnvelope;
    _pauses!.markCleared(env.payload['pauseId']! as String, env.tsWall);
  }

  /// The prescription summary in force, or null.
  PrescriptionSummary? get prescription => _prescriptions?.current;

  /// The dashboard for [today] (`YYYY-MM-DD`).
  Future<DashboardSnapshot> dashboard(String today) async => buildDashboard(
        book: _book!,
        prescription: prescription,
        today: today,
        openPauseCount: (await _pauses!.open()).length,
      );

  /// Per-day totals, for tests and exports.
  AdherenceBook get adherence => _book!;

  /// Pauses raised here.
  PauseBook get pauses => _pauses!;

  /// Reminder settings and scheduling.
  Reminders get reminders => _reminders!;

  /// Records a parent's symptom report. Publishes `AdverseEventReported`
  /// and, for [pausingKinds] or severity `severe`, raises a safety pause.
  /// Returns the pause id when one was raised.
  Future<String?> reportSymptom({
    required String kind,
    required String severity,
    bool? duringSession,
    String? note,
  }) async {
    if (!adverseEventKinds.contains(kind)) {
      throw ArgumentError.value(kind, 'kind');
    }
    if (!severities.contains(severity)) {
      throw ArgumentError.value(severity, 'severity');
    }
    final context = _context!;
    final reportId = _newId();
    context.publish(AdverseEventReportedEvent(
      reportId: reportId,
      kind: kind,
      severity: severity,
      reportedBy: 'parent',
      duringSession: duringSession,
      note: note,
    ));
    if (!pausingKinds.contains(kind) && severity != 'severe') return null;
    final pauseId = _newId();
    final reason = pauseReasonFor(kind);
    context.publish(SafetyPauseRaisedEvent(
        pauseId: pauseId, raisedBy: 'parent', reason: reason, note: note));
    await _pauses!.save(KnownPause(
        pauseId: pauseId,
        reportId: reportId,
        reason: reason,
        raisedAt: _now()));
    context.logger.info('safety pause raised',
        fields: <String, Object?>{'reason': reason});
    return pauseId;
  }

  /// Clears a pause. Returns false if unknown, already cleared, or one only
  /// a clinician may clear. The Core applies the clear only if the pause is not
  /// clinician-only.
  Future<bool> clearPause(String pauseId, {String? note}) async {
    final p = await _pauses!.byId(pauseId);
    if (p == null || !p.isOpen || p.requiresClinician) return false;
    _context!.publish(SafetyPauseClearedEvent(
        pauseId: pauseId, clearedBy: 'parent', note: note));
    await _pauses!.markCleared(pauseId, _now());
    return true;
  }

  /// Marks the parent as having seen the current prescription.
  Future<void> acknowledgePrescription() async {
    final id = prescription?.id;
    if (id != null) await _prescriptions!.acknowledge(id);
  }

  @override
  Future<void> dispose() async {
    _context = null;
  }

  String _now() {
    final t = _context!.clock.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final base =
        '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}T${two(t.hour)}:${two(t.minute)}:${two(t.second)}.${t.millisecond.toString().padLeft(3, '0')}';
    if (t.isUtc) return '${base}Z';
    final o = t.timeZoneOffset;
    return '$base${o.isNegative ? '-' : '+'}${two(o.inHours.abs())}:${two(o.inMinutes.abs() % 60)}';
  }
}
