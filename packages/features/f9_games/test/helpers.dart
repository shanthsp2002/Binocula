/// Test doubles for F9: the Kit interfaces, a stage handle that can be
/// dropped, and a geometry with a known pixels-per-degree.
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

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

/// Fixed [KitClock].
final class FixedClock implements KitClock {
  FixedClock(this.current);
  DateTime current;
  @override
  DateTime now() => current;
  @override
  int monotonicMs() => current.millisecondsSinceEpoch;
}

/// Collects log lines.
final class ListLogger implements KitLogger {
  final List<String> lines = <String>[];
  @override
  void info(String message, {Map<String, Object?>? fields}) =>
      lines.add('I $message ${fields ?? ''}');
  @override
  void warn(String message, {Map<String, Object?>? fields}) =>
      lines.add('W $message ${fields ?? ''}');
  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      lines.add('E $message $error');
}

/// A stage handle that records calls and can be dropped by the "engine".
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

  /// The engine dropped the stage for exceeding its budget.
  void drop() => active = false;
}

/// Records subscriptions and hands out stage handles.
final class FakeRegistry implements FeatureRegistry {
  final Map<EventType, List<void Function(KitEvent)>> handlers =
      <EventType, List<void Function(KitEvent)>>{};
  final FakeStageHandle vignette = FakeStageHandle(StageId.vignette);
  @override
  void on(EventType type, void Function(KitEvent event) handler) =>
      handlers.putIfAbsent(type, () => []).add(handler);
  @override
  StageHandle stage(StageId id) =>
      id == StageId.vignette ? vignette : throw UnsupportedError('undeclared');
  @override
  void provide(Capability capability, Object implementation) =>
      throw UnsupportedError('not declared');
  @override
  void provideAttention(Stream<AttentionSampleEvent> samples) =>
      throw UnsupportedError('not declared');
  @override
  void provideDistance(Stream<DistanceSample> samples) =>
      throw UnsupportedError('not declared');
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

/// A delivered Core event.
final class Delivered extends KitEvent implements EventEnvelope {
  Delivered(super.type, this.payload,
      {required this.tsWall,
      this.seq = 1,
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

/// Geometry with a settable pixels-per-degree.
final class FakeGeometry implements KitGeometry {
  double? ppd = 40.0;
  // ignore: close_sinks, owned by the test
  final StreamController<double> controller =
      StreamController<double>.broadcast();
  @override
  double? get pxPerDeg => ppd;
  @override
  double? pxFromDeg(double degrees) => ppd == null ? null : degrees * ppd!;
  @override
  Stream<double> get changes => controller.stream;
}

/// Context with fakes.
final class FakeContext implements FeatureContext {
  FakeContext(this.store, this.clock);
  @override
  final MemoryStore store;
  @override
  final FixedClock clock;
  @override
  final ListLogger logger = ListLogger();
  final FakeGeometry fakeGeometry = FakeGeometry();
  @override
  void publish(KitEvent event) => throw UnsupportedError('not declared');
  @override
  KitScheduler get scheduler => throw UnsupportedError('not declared');
  @override
  KitGeometry get geometry => fakeGeometry;
  @override
  LedgerExport get ledgerExport => throw UnsupportedError('not declared');
  @override
  KitSecretStore get secrets => throw UnsupportedError('not declared');
  @override
  T? capability<T>(Capability capability) => null;
}

/// Lets queued futures settle.
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
