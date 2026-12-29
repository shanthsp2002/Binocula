/// Test doubles for the shell's ports, shared by the shell's own suites and
/// the app's widget tests. Nothing here is used by production code.
library;

import 'dart:async';

import 'src/ports.dart';

/// An engine port a test drives by hand: records calls and parameters, and
/// emits reports on demand.
final class FakeEnginePort implements EnginePort {
  /// Creates a fake with the given Flutter texture id.
  FakeEnginePort({this.textureId = 1});

  /// Calls in order: `load`, `mask`, `play`, `pause`.
  final List<String> calls = <String>[];

  /// Every parameter set pushed, in order.
  final List<Map<String, Object?>> params = <Map<String, Object?>>[];

  /// The last content loaded.
  ContentRef? loaded;

  /// Handle the next mask upload returns.
  int nextTexture = 1;

  /// Whether [dispose] ran.
  bool disposed = false;

  @override
  final int textureId;

  // ignore: close_sinks, closed in dispose
  final StreamController<EngineReport> _reports =
      StreamController<EngineReport>.broadcast(sync: true);

  @override
  Future<void> load(ContentRef content) async {
    loaded = content;
    calls.add('load');
  }

  @override
  Future<int> uploadMask(List<int> rg8,
      {required int widthPx, required int heightPx}) async {
    calls.add('mask');
    return nextTexture++;
  }

  @override
  void setParams(Map<String, Object?> paramsJson) => params.add(paramsJson);

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Stream<EngineReport> get reports => _reports.stream;

  @override
  Future<void> dispose() async {
    disposed = true;
    await _reports.close();
  }

  /// Emits [r] to the driver.
  void report(EngineReport r) {
    if (!_reports.isClosed) _reports.add(r);
  }

  /// One second of playback at [positionMs], then lets futures settle.
  Future<void> second(int positionMs) async {
    report(EngineStatsReport(
        positionMs: positionMs, frameTimeP95Ms: 12.0, droppedFrames: 0));
    await settleFutures();
  }
}

/// Lets queued futures settle.
Future<void> settleFutures() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
