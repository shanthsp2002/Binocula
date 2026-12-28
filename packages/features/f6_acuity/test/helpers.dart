/// Test doubles for F6: the Kit interfaces, a seeded random source, a
/// simulated child with a known acuity, and a schema check for events.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f6_acuity/f6_acuity.dart';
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

/// Reads a JSON object from the repository.
Map<String, Object?> readJson(String relative) =>
    jsonDecode(File('${repoRoot().path}/$relative').readAsStringSync())
        as Map<String, Object?>;

/// iPhone 12 pixel density from `Specs/devices/display_profiles.json`.
double iphone12PxPerCm() {
  final profiles = readJson('Specs/devices/display_profiles.json');
  final list = (profiles['profiles']! as List).cast<Map<String, Object?>>();
  final p = list.firstWhere((p) => p['id'] == 'iphone_12');
  return ((p['physical']! as Map)['pxPerCm']! as num).toDouble();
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

/// Records subscriptions and provided capabilities.
final class FakeRegistry implements FeatureRegistry {
  final Map<Capability, Object> provided = <Capability, Object>{};
  final Map<EventType, List<void Function(KitEvent)>> handlers =
      <EventType, List<void Function(KitEvent)>>{};
  @override
  void on(EventType type, void Function(KitEvent event) handler) =>
      handlers.putIfAbsent(type, () => []).add(handler);
  @override
  StageHandle stage(StageId id) => throw UnsupportedError('no stages');
  @override
  void provide(Capability capability, Object implementation) =>
      provided[capability] = implementation;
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

/// Context with fakes.
final class FakeContext implements FeatureContext {
  FakeContext(this.store, this.clock);
  @override
  final MemoryStore store;
  @override
  final FixedClock clock;
  @override
  final ListLogger logger = ListLogger();
  final List<KitEvent> published = <KitEvent>[];
  @override
  void publish(KitEvent event) => published.add(event);
  @override
  KitScheduler get scheduler => throw UnsupportedError('not declared');
  @override
  KitGeometry get geometry => throw UnsupportedError('no session');
  @override
  LedgerExport get ledgerExport => throw UnsupportedError('not declared');
  @override
  KitSecretStore get secrets => throw UnsupportedError('not declared');
  @override
  T? capability<T>(Capability capability) => null;
}

/// A child with a true acuity, answering by a psychometric function: the
/// chance of a correct match goes from guessing (one in four) well above
/// threshold to near certain well below it, with a small lapse rate.
final class SimulatedChild {
  SimulatedChild(this.trueLogMar, this.random,
      {this.lapse = 0.02, this.slope = 0.05});
  final double trueLogMar;
  final Random random;
  final double lapse;
  final double slope;

  /// Probability of a correct match for a symbol at [logMar].
  double pCorrect(double logMar) {
    final x = (logMar - trueLogMar) / slope;
    final psychometric = 1.0 / (1.0 + exp(-x));
    return 0.25 + 0.75 * psychometric * (1.0 - lapse);
  }

  /// Answers [spec]'s single symbol.
  String answer(OptotypeSpec spec) {
    final shown = spec.symbols.single;
    if (random.nextDouble() < pCorrect(spec.logMar)) return shown;
    final others = spec.set.symbols.where((s) => s != shown).toList();
    return others[random.nextInt(others.length)];
  }
}

/// Runs [test] to completion with [child].
EyeResult runEye(EyeTest test, SimulatedChild child) {
  while (!test.done) {
    final p = test.next()!;
    test.answer(child.answer(p.spec));
  }
  return test.result;
}

/// Runs a whole check with one child per eye.
AcuityResult runCheck(AcuityCheck check, Map<Eye, SimulatedChild> children) {
  while (!check.done) {
    final p = check.next();
    if (p == null) break;
    check.answer(children[check.eyeTest.eye]!.answer(p.spec));
  }
  return check.result;
}

/// Validates an event payload against `events.schema.json#/$defs/<name>`.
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
