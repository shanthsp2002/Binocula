/// Test doubles for the Kit interfaces (store, clock, logger, registry with
/// context with scheduler and capabilities) and a schema validator for
/// event payloads, read from `Specs/schemas`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:json_schema/json_schema.dart';

/// Walks up to the repository root (the directory holding `Specs`).
Directory repoRoot() {
  var dir = Directory.current;
  while (!Directory('${dir.path}/Specs').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repository root not found');
    dir = parent;
  }
  return dir;
}

/// In-memory [FeatureStore].
final class MemoryStore implements FeatureStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> get(String key) async => values[key];
  @override
  Future<void> set(String key, String value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
}

/// Settable [KitClock].
final class FixedClock implements KitClock {
  FixedClock(this.wall);
  DateTime wall;
  @override
  DateTime now() => wall;
  @override
  int monotonicMs() => 0;
}

/// Collects log lines.
final class ListLogger implements KitLogger {
  final List<String> lines = <String>[];
  @override
  void info(String message, {Map<String, Object?>? fields}) =>
      lines.add('info $message');
  @override
  void warn(String message, {Map<String, Object?>? fields}) =>
      lines.add('warn $message');
  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      lines.add('error $message');
}

/// Accepts everything, records requests.
final class FakeScheduler implements KitScheduler {
  final Map<String, ReminderRequest> reminders = <String, ReminderRequest>{};
  ScheduleRefusal? refuseWith;
  @override
  Future<ScheduleResult> scheduleDaily(ReminderRequest request) async {
    if (refuseWith != null) return ScheduleResult.refused(refuseWith!);
    reminders[request.id] = request;
    return const ScheduleResult.accepted();
  }

  @override
  Future<void> cancel(String id) async => reminders.remove(id);
  @override
  Future<List<String>> scheduled() async => reminders.keys.toList();
}

/// A prescription provider with a settable summary.
final class FakePrescriptions implements PrescriptionProvider {
  PrescriptionSummary? summary;
  final List<String> acknowledged = <String>[];
  @override
  PrescriptionSummary? get current => summary;
  @override
  Stream<PrescriptionSummary> get changes => const Stream.empty();
  @override
  Future<void> acknowledge(String id) async => acknowledged.add(id);
}

/// Records subscriptions and provided capabilities; lets tests deliver
/// events to handlers.
final class FakeRegistry implements FeatureRegistry {
  final Map<Capability, Object> provided = <Capability, Object>{};
  final Map<EventType, List<void Function(KitEvent)>> handlers =
      <EventType, List<void Function(KitEvent)>>{};
  @override
  void on(EventType type, void Function(KitEvent event) handler) =>
      handlers.putIfAbsent(type, () => []).add(handler);
  final FakeStageHandle blur = FakeStageHandle(StageId.fixationBlur);
  Stream<AttentionSampleEvent>? attention;
  Stream<DistanceSample>? distance;
  @override
  StageHandle stage(StageId id) => blur;
  @override
  void provide(Capability capability, Object implementation) =>
      provided[capability] = implementation;
  @override
  void provideAttention(Stream<AttentionSampleEvent> samples) =>
      attention = samples;
  @override
  void provideDistance(Stream<DistanceSample> samples) => distance = samples;
  @override
  void addContentSource(ContentSource source) =>
      throw UnsupportedError('not declared');
  @override
  void addDisplayMode(DisplayModeEncoder encoder) =>
      throw UnsupportedError('not declared');

  /// Delivers [event] to every handler of its type.
  void deliver(KitEvent event) {
    for (final h in handlers[event.type] ?? const <void Function(KitEvent)>[]) {
      h(event);
    }
  }
}

/// A delivered event, as the Kernel's bus would hand it over.
final class Delivered extends KitEvent implements EventEnvelope {
  Delivered(super.type, this.payload,
      {required this.seq,
      required this.tsWall,
      this.sessionId,
      this.source = 'core'});
  @override
  final int seq;
  @override
  final String tsWall;
  @override
  final String? sessionId;
  @override
  final String source;
  @override
  final Map<String, Object?> payload;
  @override
  Map<String, Object?> toJson() => payload;
}

/// Context with a fake scheduler and prescription provider.
final class FakeContext implements FeatureContext {
  FakeContext(this.store, this.clock);
  @override
  final FeatureStore store;
  @override
  final KitClock clock;
  @override
  final ListLogger logger = ListLogger();
  final List<KitEvent> published = <KitEvent>[];
  final FakeScheduler fakeScheduler = FakeScheduler();
  final FakePrescriptions prescriptions = FakePrescriptions();
  @override
  void publish(KitEvent event) => published.add(event);
  @override
  KitScheduler get scheduler => fakeScheduler;
  final FakeGeometry fakeGeometry = FakeGeometry();
  @override
  KitGeometry get geometry => fakeGeometry;
  @override
  LedgerExport get ledgerExport => throw UnsupportedError('not declared');
  @override
  KitSecretStore get secrets => throw UnsupportedError('not declared');
  @override
  T? capability<T>(Capability capability) =>
      capability == Capability.prescription ? prescriptions as T : null;
}

/// Validates a payload against `events.schema.json#/$defs/<name>`.
List<String> validateEvent(String schemaName, Map<String, Object?> payload) {
  final dir = Directory('${repoRoot().path}/Specs/schemas');
  final raw = <String, Map<String, Object?>>{
    for (final f in dir.listSync().whereType<File>())
      if (f.path.endsWith('.schema.json'))
        f.uri.pathSegments.last:
            jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
  };
  final schema = JsonSchema.create(raw['events.schema.json']!,
      refProvider:
          RefProvider.sync((ref) => raw[Uri.parse(ref).pathSegments.last]));
  return schema
      .resolvePath(Uri.parse('#/\$defs/$schemaName'))
      .validate(payload)
      .errors
      .map((e) => '${e.instancePath}: ${e.message}')
      .toList();
}

/// A prescription summary: 60 minutes a day, 6 days a week from 10 January
/// 2027, follow-ups 7 February and 4 April, 14 days grace.
PrescriptionSummary localRx(
        {int dailyMinutes = 60, String validFrom = '2027-01-10'}) =>
    PrescriptionSummary(
      id: '7a2d1d3e-0000-4000-8000-00000000aaaa',
      childId: 'c0ffee00-0000-4000-8000-000000000001',
      source: 'local',
      validFrom: validFrom,
      validTo: null,
      dailyMinutes: dailyMinutes,
      daysPerWeek: 6,
      courseWeeks: 12,
      followUps: const ['2027-02-07', '2027-04-04'],
      followUpGraceDays: 14,
      clinicianLocked: false,
    );

/// Geometry with a settable pixels per degree.
final class FakeGeometry implements KitGeometry {
  double? ppd = 40.0;
  // ignore: close_sinks
  final StreamController<double> controller =
      StreamController<double>.broadcast();
  @override
  double? get pxPerDeg => ppd;
  @override
  double? pxFromDeg(double degrees) => ppd == null ? null : degrees * ppd!;
  @override
  Stream<double> get changes => controller.stream;
}

/// Records stage calls.
final class FakeStageHandle implements StageHandle {
  FakeStageHandle(this.id);
  @override
  final StageId id;
  final List<String> calls = <String>[];
  StageParams? last;
  bool active = false;
  @override
  bool get isActive => active;
  @override
  void enable(StageParams params) {
    calls.add('enable');
    last = params;
    active = true;
  }

  @override
  void update(StageParams params) {
    calls.add('update');
    last = params;
  }

  @override
  void disable() {
    calls.add('disable');
    active = false;
  }
}

/// A camera the test drives by hand.
final class FakeFaceSource implements FaceSource {
  final StreamController<FaceObservation> controller =
      StreamController<FaceObservation>.broadcast();
  int starts = 0;
  int stops = 0;
  @override
  Stream<FaceObservation> get observations => controller.stream;
  @override
  CameraIntrinsics get intrinsics => const CameraIntrinsics(
      focalLengthPx: 600, frameWidthPx: 640, frameHeightPx: 480);
  @override
  Future<void> start() async => starts++;
  @override
  Future<void> stop() async => stops++;

  /// Emits [o] and lets the stream deliver it.
  Future<void> emit(FaceObservation o) async {
    controller.add(o);
    await Future<void>.delayed(Duration.zero);
  }
}
