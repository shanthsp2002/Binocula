/// Shared setup for the widget tests: a real runtime over an in-memory
/// database and the repository's specification files, the shell's fake
/// engine, and no platform plugins at all.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:binocula/src/adapters.dart' show PickedVideo;
import 'package:binocula/src/services.dart';
import 'package:binocula/src/ui/root.dart';
import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart' show ContentItem;
import 'package:binocula_shell/binocula_shell.dart';
import 'package:binocula_shell/testing.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:f7_content/f7_content.dart';
import 'package:flutter_test/flutter_test.dart';

/// The repository root, found from the test's working directory.
Directory repoRoot() {
  var dir = Directory.current;
  while (!File('${dir.path}/Specs/render/goldens/manifest.json').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('Specs/ not found');
    dir = parent;
  }
  return dir;
}

Map<String, Object?> _readJson(String relative) =>
    jsonDecode(File('${repoRoot().path}/$relative').readAsStringSync())
        as Map<String, Object?>;

/// The specification assets straight from `Specs/`.
SpecAssets loadSpecs() {
  final dir = Directory('${repoRoot().path}/Specs/schemas');
  return SpecAssets(
    schemas: {
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('.schema.json'))
          f.uri.pathSegments.last:
              _readJson('Specs/schemas/${f.uri.pathSegments.last}'),
    },
    displayProfiles: _readJson('Specs/devices/display_profiles.json'),
    therapyGeometry: _readJson('Specs/devices/therapy_geometry.json'),
  );
}

/// A known tier-1 phone.
const DeviceDescription iphone12 = DeviceDescription(
  platform: 'ios',
  modelId: 'iphone_12',
  formFactor: 'phone',
  landscapePx: [2532, 1170],
  pxPerCm: 181.1,
  refreshHz: 60,
  tier: 1,
);

/// A phone no profile knows, so the Core computes its geometry and F1's
/// screen check can confirm or correct it.
const DeviceDescription unknownPhone = DeviceDescription(
  platform: 'android',
  modelId: 'acme_z1',
  formFactor: 'phone',
  landscapePx: [2400, 1080],
  pxPerCm: 160.0,
  refreshHz: 90,
);

/// Reminders go nowhere.
final class NoNotifications implements NotificationBackend {
  @override
  Future<void> scheduleDaily(
      String key, int hour, int minute, String title, String body) async {}

  @override
  Future<void> cancel(String key) async {}
}

/// UUID-shaped ids in sequence (the schemas require UUIDs).
String Function() idSource([int block = 1]) {
  var n = 0;
  return () => uuidFor(block, ++n);
}

/// A deterministic, schema-valid UUID for test fixtures.
String uuidFor(int block, int n) =>
    '${block.toRadixString(16).padLeft(8, '0')}-0000-4000-8000-'
    '${n.toRadixString(16).padLeft(12, '0')}';

/// The test child's id.
final String childId = uuidFor(0xc, 1);

/// The test prescription's id.
final String prescriptionId = uuidFor(0xa, 1);

/// The test show's id.
final String showId = uuidFor(0x5, 1);

/// The test's handles on the app.
final class Harness {
  Harness._(this.services, this.clock, this.engines);

  /// Boots a runtime at [wall] with no child, and wraps it. The runtime is
  /// opened under [WidgetTester.runAsync] so its own timers (the ledger's
  /// auto-flush) are real, not fake-time ones the test would have to pump.
  static Future<Harness> boot(WidgetTester tester,
      {DateTime? wall,
      PickedVideo? video,
      DeviceDescription device = iphone12}) async {
    final clock = FakeClock(wall: wall ?? DateTime.utc(2027, 1, 12, 15));
    final runtime =
        (await tester.runAsync(() => Bootstrap.start(BootstrapConfig(
              databasePath: ':memory:',
              specs: loadSpecs(),
              device: device,
              keyStore: InMemoryKeyStore(),
              clock: clock,
              notifications: NoNotifications(),
              validation: ValidationMode.strict,
            ))))!;
    final engines = <FakeEnginePort>[];
    final services = AppServices(
      runtime: runtime,
      engineFactory: (
          {required int viewportWidthPx, required int viewportHeightPx}) async {
        final e = FakeEnginePort(textureId: 42);
        engines.add(e);
        return e;
      },
      ports: FeaturePorts(
        faceSource: _NoCamera(),
        portalTransport: _NoPortal(),
        catalogTransport: _NoCatalog(),
        downloader: _NoDownloader(),
        publisherKeys: const <String, List<int>>{},
        newId: idSource(2),
        reducedMotion: () => true,
      ),
      newId: idSource(3),
      pickVideo: () async => video,
    );
    return Harness._(services, clock, engines);
  }

  /// The services the app runs on.
  final AppServices services;

  /// The runtime's clock.
  final FakeClock clock;

  /// Every engine the coordinator created, in order.
  final List<FakeEnginePort> engines;

  /// Pumps the app.
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(BinoculaApp(services: services));
    await settle(tester);
  }

  /// Binds a child and loads features, as setup would.
  Future<void> withChild() => services.createChild(ChildProfile(
        id: childId,
        nickname: 'Mia',
        avatar: 'fox',
        birthMonth: 6,
        birthYear: 2021,
        amblyopicEye: 'left',
        createdAt: clock.now().toUtc().toIso8601String(),
      ));

  /// Saves the default local prescription from today.
  void withPrescription() =>
      services.savePrescription(const LocalPrescriptionDraft().toPrescription(
          id: prescriptionId,
          childId: childId,
          validFrom: services.today(),
          geometry: services.runtime.therapyGeometry));

  /// Imports one local show.
  Future<void> withShow({int minutes = 20}) =>
      services.runtime.localContent.import(
          id: showId,
          title: 'Space Pups',
          durationMs: minutes * 60000,
          ageBand: ageBandFor(5),
          path: '/videos/space_pups.mp4');

  /// Closes the runtime. Shutdown drains the event bus on zero-delay
  /// timers and microtasks that live in the test's fake zone, so it only
  /// completes while the tester pumps; register it with
  /// `addTearDown(() => h.dispose(tester))`.
  Future<void> dispose(WidgetTester tester) async {
    var finished = false;
    Object? failure;
    unawaited(services.runtime.shutdown().then((_) => finished = true,
        onError: (Object e) {
      failure = e;
      finished = true;
    }));
    for (var i = 0; i < 2000 && !finished; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    if (!finished) throw StateError('runtime shutdown did not complete');
    if (failure != null) throw failure!;
  }
}

final class _NoCamera implements FaceSource {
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

final class _NoPortal implements PortalTransport {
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

final class _NoCatalog implements CatalogTransport {
  @override
  Future<CatalogFetch?> fetch({String? etag}) async => null;
}

final class _NoDownloader implements Downloader {
  @override
  Stream<DownloadProgress> download(ContentItem item) => const Stream.empty();
  @override
  Future<void> delete(String path) async {}
}

/// Pumps until the screen is still, giving up after twenty seconds of fake
/// time so a stuck future fails the test instead of hanging it.
Future<int> settle(WidgetTester tester) => tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 20));
