/// Test doubles for the Kit interfaces and a schema validator for the
/// `CalibrationUpdated` payload, read from `Specs/schemas`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:binocula_kit/binocula_kit.dart';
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

/// Fixed-time [KitClock].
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

/// Records provided capabilities and subscriptions.
final class FakeRegistry implements FeatureRegistry {
  final Map<Capability, Object> provided = <Capability, Object>{};

  @override
  void on(EventType type, void Function(KitEvent event) handler) =>
      throw UnsupportedError('not declared');

  @override
  StageHandle stage(StageId id) => throw UnsupportedError('not declared');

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
}

/// Records published events.
final class FakeContext implements FeatureContext {
  FakeContext(this.store, this.clock);

  @override
  final FeatureStore store;

  @override
  final KitClock clock;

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
  T? capability<T>(Capability capability) =>
      throw UnsupportedError('not declared');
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
  final schema = JsonSchema.create(
    raw['events.schema.json']!,
    refProvider:
        RefProvider.sync((ref) => raw[Uri.parse(ref).pathSegments.last]),
  );
  final result =
      schema.resolvePath(Uri.parse('#/\$defs/$schemaName')).validate(payload);
  return result.errors.map((e) => '${e.instancePath}: ${e.message}').toList();
}
