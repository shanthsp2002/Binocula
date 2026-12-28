/// Test doubles for F8: the Kit interfaces and an iPhone 12 screen.
library;

import 'dart:convert';
import 'dart:io';

import 'package:binocula_kit/binocula_kit.dart';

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

/// iPhone 12 physical fields from `Specs/devices/display_profiles.json`.
({double pxPerCm, double widthCm, int widthPx, int heightPx}) iphone12() {
  final profiles = readJson('Specs/devices/display_profiles.json');
  final list = (profiles['profiles']! as List).cast<Map<String, Object?>>();
  final p = (list.firstWhere((p) => p['id'] == 'iphone_12')['physical']! as Map)
      .cast<String, Object?>();
  final px = (p['landscapePx']! as List).cast<int>();
  return (
    pxPerCm: (p['pxPerCm']! as num).toDouble(),
    widthCm: (p['widthCm']! as num).toDouble(),
    widthPx: px[0],
    heightPx: px[1],
  );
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

/// Records provided capabilities and display modes.
final class FakeRegistry implements FeatureRegistry {
  final Map<Capability, Object> provided = <Capability, Object>{};
  final List<DisplayModeEncoder> modes = <DisplayModeEncoder>[];
  @override
  void on(EventType type, void Function(KitEvent event) handler) =>
      throw UnsupportedError('not declared');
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
  void addDisplayMode(DisplayModeEncoder encoder) => modes.add(encoder);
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
  @override
  void publish(KitEvent event) => throw UnsupportedError('not declared');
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
