/// Platform adapters (docs/design/app-shell-plan.md, workstream E): each
/// implements one port of the shell or a feature over a plugin, and holds
/// no decisions. Where a plugin is not yet chosen the adapter is a stub
/// that says so; the shell and the features run against the interfaces
/// either way, which is how the headless suites test them.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:binocula_camera/binocula_camera.dart' as cam;
import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_engine/binocula_engine.dart' as eng;
import 'package:binocula_kit/binocula_kit.dart' show ContentItem;
import 'package:binocula_shell/binocula_shell.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:f7_content/f7_content.dart';

/// `DichopticEngine` as the shell's engine port: a one-to-one mapping of
/// calls and events (plan, B.4).
final class DichopticEnginePort implements EnginePort {
  /// Wraps [engine], whose output texture is [textureId].
  DichopticEnginePort(this.engine, {required this.textureId});

  /// The native engine.
  final eng.DichopticEngine engine;

  @override
  final int textureId;

  @override
  Future<void> load(ContentRef content) => engine.load(switch (content) {
        FileContentRef() => eng.LocalFileSource(content.path),
        StreamContentRef() => eng.StreamSource(content.url),
      });

  @override
  Future<int> uploadMask(List<int> rg8,
          {required int widthPx, required int heightPx}) =>
      engine.uploadMask(rg8, widthPx: widthPx, heightPx: heightPx);

  @override
  void setParams(Map<String, Object?> paramsJson) =>
      engine.setParams(paramsJson);

  @override
  Future<void> play() => engine.play();

  @override
  Future<void> pause() => engine.pause();

  @override
  Stream<EngineReport> get reports => engine.events.map((e) => switch (e) {
        eng.EngineStats() => EngineStatsReport(
            positionMs: e.positionMs,
            frameTimeP95Ms: e.frameTimeP95Ms,
            droppedFrames: e.droppedFrames),
        eng.EngineStageDropped() => EngineStageDroppedReport(
            stageId: e.stageId, measuredMs: e.measuredMs, budgetMs: e.budgetMs),
        eng.EngineFailure() =>
          EngineFailureReport(code: e.code, message: e.message, fatal: e.fatal),
        eng.EngineEnded() => const EngineEndedReport(),
      });

  @override
  Future<void> dispose() => engine.dispose();
}

/// The camera plugin as F4's face source: a one-to-one mapping. The plugin
/// contract carries exactly the numbers F4 consumes and nothing else
/// (design 5.5), so nothing is computed here.
final class CameraFaceSource implements FaceSource {
  /// Wraps [camera].
  CameraFaceSource(this.camera);

  /// The native camera.
  final cam.BinoculaCamera camera;

  @override
  Stream<FaceObservation> get observations =>
      camera.samples.map((s) => FaceObservation(
            tMonoMs: s.tMonoMs,
            facePresent: s.facePresent,
            confidence: s.confidence,
            interpupillaryPx: s.interpupillaryPx,
            faceCenterX: s.faceCenterX,
            faceCenterY: s.faceCenterY,
            irisOffsetX: s.irisOffsetX,
            irisOffsetY: s.irisOffsetY,
            headYawDeg: s.headYawDeg,
            headPitchDeg: s.headPitchDeg,
          ));

  @override
  CameraIntrinsics get intrinsics => CameraIntrinsics(
      focalLengthPx: camera.intrinsics.focalLengthPx,
      frameWidthPx: camera.intrinsics.frameWidthPx,
      frameHeightPx: camera.intrinsics.frameHeightPx);

  @override
  Future<void> start() => camera.start();

  @override
  Future<void> stop() => camera.stop();
}

/// Secure storage. Open: `flutter_secure_storage` with hardware backing
/// where available (plan, workstream E).
final class PlatformKeyStore implements KeyStore {
  @override
  Future<String?> read(String key) =>
      throw UnimplementedError('secure storage adapter');

  @override
  Future<void> write(String key, String value) =>
      throw UnimplementedError('secure storage adapter');

  @override
  Future<void> delete(String key) =>
      throw UnimplementedError('secure storage adapter');
}

/// Local notifications. Open: `flutter_local_notifications`.
final class LocalNotificationBackend implements NotificationBackend {
  @override
  Future<void> scheduleDaily(
          String key, int hour, int minute, String title, String body) =>
      throw UnimplementedError('notifications adapter');

  @override
  Future<void> cancel(String key) =>
      throw UnimplementedError('notifications adapter');
}

/// F5's portal client. Open: pinned TLS 1.3 (design 5.8).
final class PinnedPortalTransport implements PortalTransport {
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

/// F7's catalogue fetch. Open: HTTPS with etag.
final class HttpsCatalogTransport implements CatalogTransport {
  @override
  Future<CatalogFetch?> fetch({String? etag}) async => null;
}

/// F7's downloads. Open: background downloads with licence persistence.
final class PlatformDownloader implements Downloader {
  @override
  Stream<DownloadProgress> download(ContentItem item) =>
      throw UnimplementedError('downloads adapter');

  @override
  Future<void> delete(String path) =>
      throw UnimplementedError('downloads adapter');
}

/// The feature ports for this build.
FeaturePorts buildFeaturePorts() => FeaturePorts(
      faceSource: CameraFaceSource(platformCamera()),
      portalTransport: PinnedPortalTransport(),
      catalogTransport: HttpsCatalogTransport(),
      downloader: PlatformDownloader(),
      publisherKeys: const <String, List<int>>{},
      newId: newUuid,
      reducedMotion: () => false,
    );

/// Creates the native engine for a block: the plugin instance, its output
/// texture at the viewport size, and the port over it. Open: the federated
/// plugin instance (plan, workstream B).
Future<EnginePort> platformEngineFactory(
    {required int viewportWidthPx, required int viewportHeightPx}) async {
  final eng.DichopticEngine engine = platformEngine();
  final textureId = await engine.createTexture(
      widthPx: viewportWidthPx, heightPx: viewportHeightPx);
  return DichopticEnginePort(engine, textureId: textureId);
}

/// The native engine plugin instance. Open: the federated plugin.
eng.DichopticEngine platformEngine() =>
    throw UnimplementedError('engine plugin instance');

/// The platform camera plugin instance. Open: the federated plugin.
cam.BinoculaCamera platformCamera() =>
    throw UnimplementedError('camera plugin instance');

/// This device as the platform reports it. Open: model to profile-id
/// mapping and pixel density from `MediaQuery` and the platform.
Future<DeviceDescription> describeDevice() async =>
    throw UnimplementedError('device description');

/// Where the database lives. Open: application support directory.
Future<String> databasePath() async =>
    throw UnimplementedError('database path');

/// The SQLCipher key from secure storage. Open.
Future<String?> databaseKey() async => null;

/// Picks a video file through the system file picker and returns its path
/// and running time, or null if the parent cancelled. Open: `file_picker`
/// and a duration probe (plan, workstream D).
Future<PickedVideo?> pickVideo() async =>
    throw UnimplementedError('file picker adapter');

/// A video the parent chose to import.
final class PickedVideo {
  /// Creates a picked video.
  const PickedVideo(
      {required this.path, required this.title, required this.durationMs});

  /// Absolute file path.
  final String path;

  /// Title to show, from the file name.
  final String title;

  /// Running time.
  final int durationMs;
}

final math.Random _uuidRandom = math.Random.secure();

/// UUID v4 for ids, from the platform's secure random source.
String newUuid() {
  final b = List<int>.generate(16, (_) => _uuidRandom.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}
