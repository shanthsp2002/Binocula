/// Test doubles and fixtures for the shell: a hand-driven engine, the
/// repository's specification files, and null adapters for the features'
/// ports.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:f7_content/f7_content.dart';

/// The install-key fingerprint the ledger tests use.
const String testFingerprint =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';

/// Walks up to the directory holding `Specs/`.
Directory repoRoot() {
  var dir = Directory.current;
  while (!Directory('${dir.path}/Specs').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repository root not found');
    dir = parent;
  }
  return dir;
}

/// Parses a JSON file under the repository root.
Map<String, Object?> readJson(String relative) =>
    jsonDecode(File('${repoRoot().path}/$relative').readAsStringSync())
        as Map<String, Object?>;

/// The bundled specification assets, read from `Specs/`.
SpecAssets loadSpecs() {
  final dir = Directory('${repoRoot().path}/Specs/schemas');
  return SpecAssets(
    schemas: {
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('.schema.json'))
          f.uri.pathSegments.last:
              readJson('Specs/schemas/${f.uri.pathSegments.last}'),
    },
    displayProfiles: readJson('Specs/devices/display_profiles.json'),
    therapyGeometry: readJson('Specs/devices/therapy_geometry.json'),
  );
}

/// An iPhone 12 as the platform would describe it.
const DeviceDescription iphone12 = DeviceDescription(
  platform: 'ios',
  modelId: 'iphone_12',
  formFactor: 'phone',
  landscapePx: [2532, 1170],
  pxPerCm: 181.1,
  refreshHz: 60,
  tier: 1,
);

/// A phone no profile knows.
const DeviceDescription unknownPhone = DeviceDescription(
  platform: 'android',
  modelId: 'acme_z1',
  formFactor: 'phone',
  landscapePx: [2400, 1080],
  pxPerCm: 160.0,
  refreshHz: 90,
);

/// The example child and prescription from `Specs/schemas/examples`.
ChildProfile exampleChild() => ChildProfile.fromJson(
    readJson('Specs/schemas/examples/valid/child_profile/basic.json'));

/// The local ramp prescription example.
Prescription exampleRamp() => Prescription.fromJson(
    readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));

/// UUIDs in sequence.
String Function() idSource() {
  var n = 0;
  return () =>
      '7a2d1d3e-0000-4000-8000-0000000${(++n).toString().padLeft(5, '0')}';
}

/// A configuration on an in-memory database.
BootstrapConfig testConfig(
        {required FakeClock clock,
        KeyStore? keys,
        DeviceDescription device = iphone12,
        ValidationMode validation = ValidationMode.strict}) =>
    BootstrapConfig(
      databasePath: ':memory:',
      specs: loadSpecs(),
      device: device,
      keyStore: keys ?? InMemoryKeyStore(),
      clock: clock,
      notifications: RecordingNotificationBackend(),
      validation: validation,
    );

/// An engine the test drives by hand.
final class FakeEngine implements EnginePort {
  final List<String> calls = <String>[];
  final List<Map<String, Object?>> params = <Map<String, Object?>>[];
  ContentRef? loaded;
  int nextTexture = 1;
  bool disposed = false;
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
  void report(EngineReport r) => _reports.add(r);

  /// One second of playback at [positionMs].
  Future<void> second(int positionMs) async {
    report(EngineStatsReport(
        positionMs: positionMs, frameTimeP95Ms: 12.0, droppedFrames: 0));
    await settle();
  }
}

/// Lets queued futures settle.
Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// A camera that never sees anyone.
final class NoCamera implements FaceSource {
  @override
  Stream<FaceObservation> get observations => const Stream.empty();
  @override
  CameraIntrinsics get intrinsics => const CameraIntrinsics(
      focalLengthPx: 600, frameWidthPx: 640, frameHeightPx: 480);
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
}

/// A portal that is never reached.
final class NoPortal implements PortalTransport {
  @override
  Future<PairResponse> pair(String code, String devicePublicKey) =>
      throw const PortalException(PortalFailure.unreachable);
  @override
  Future<PushAck> pushSegment(String deviceToken, SignedSegment segment) =>
      throw const PortalException(PortalFailure.unreachable);
  @override
  Future<void> pushSummaries(
          String deviceToken, List<Map<String, Object?>> summaries) =>
      throw const PortalException(PortalFailure.unreachable);
  @override
  Future<PullResponse> pull(String deviceToken, String cursor) =>
      throw const PortalException(PortalFailure.unreachable);
  @override
  Future<void> unpair(String deviceToken) =>
      throw const PortalException(PortalFailure.unreachable);
}

/// A catalogue that is never fetched.
final class NoCatalog implements CatalogTransport {
  @override
  Future<CatalogFetch?> fetch({String? etag}) async => null;
}

/// Never asked to move bytes.
final class NoDownloader implements Downloader {
  @override
  Stream<DownloadProgress> download(ContentItem item) => const Stream.empty();
  @override
  Future<void> delete(String path) async {}
}

/// Feature ports with null adapters.
FeaturePorts nullPorts(String Function() newId) => FeaturePorts(
      faceSource: NoCamera(),
      portalTransport: NoPortal(),
      catalogTransport: NoCatalog(),
      downloader: NoDownloader(),
      publisherKeys: const <String, List<int>>{},
      newId: newId,
      reducedMotion: () => false,
    );
