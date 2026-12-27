/// F4 Gaze and Presence inside the real Kernel, driving a real session.
///
/// The Kernel's sensor hub is attached to a running `SessionEngine`, as the
/// Session Shell does, and a hand-driven camera feeds F4. Checks:
/// - ticks carry `attentive`, `facePresent`, `gazeOnScreen` and
///   `distanceCm` from F4's samples, and looking away costs the dose;
/// - a measured distance moves pixels per degree and ledgers
///   `GeometryChanged` with source `measured`, and `context.geometry`
///   reports the new value, so the blur radius in pixels follows;
/// - the blur stage receives parameters equal to the Core's own
///   `BlurStageParams` for the same gaze, and F4's blur spec equals
///   `Specs/devices/therapy_geometry.json`;
/// - the child out of range for 30 seconds pauses the block
///   (`distanceOutOfRange`), and nothing is counted meanwhile;
/// - the kill switch drops F4's streams: ticks go back to `attentive =
///   null` and the ledger stays intact; a rogue feature using the dose hook
///   undeclared is disabled.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:test/test.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';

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

Map<String, Object?> readJson(String relative) =>
    jsonDecode(File('${repoRoot().path}/$relative').readAsStringSync())
        as Map<String, Object?>;

final class FakeDriver implements RenderDriver {
  int next = 1;
  @override
  Future<int> uploadMask(Uint8List rg8,
          {required int widthPx, required int heightPx}) async =>
      next++;
  @override
  void setParams(Map<String, Object?> paramsJson) {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
}

/// A camera the test drives by hand.
final class HandCamera implements FaceSource {
  final StreamController<FaceObservation> controller =
      StreamController<FaceObservation>.broadcast();
  @override
  Stream<FaceObservation> get observations => controller.stream;
  @override
  CameraIntrinsics get intrinsics => const CameraIntrinsics(
      focalLengthPx: 600, frameWidthPx: 640, frameHeightPx: 480);
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}

  Future<void> emit(FaceObservation o) async {
    controller.add(o);
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late SpecSchemaValidator validator;
  late CoreDatabase db;
  late FakeClock clock;
  late Ledger ledger;
  late ChildProfile child;
  late Prescription rx;
  late TherapyGeometry geometryConst;
  late DeviceGeometry device;
  late RecordingStageController stages;
  var ids = 0;
  String newId() =>
      '7a2d1d3e-0000-4000-8000-0000000${(++ids).toString().padLeft(5, '0')}';

  setUpAll(() {
    final dir = Directory('${repoRoot().path}/Specs/schemas');
    validator = SpecSchemaValidator({
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('.schema.json'))
          f.uri.pathSegments.last:
              readJson('Specs/schemas/${f.uri.pathSegments.last}'),
    });
    geometryConst = TherapyGeometry.fromJson(
        readJson('Specs/devices/therapy_geometry.json'));
    final profiles = DisplayProfiles.fromJson(
        readJson('Specs/devices/display_profiles.json'));
    device = DeviceGeometry.fromProfile(profiles.byId('iphone_12')!,
        deviceId: 'dev_1',
        geometryVersion: geometryConst.version,
        updatedAt: '2027-01-12T16:00:00.000Z');
  });

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 100000);
    ledger = Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
    await ledger.open();
    child = ChildProfile.fromJson(
        readJson('Specs/schemas/examples/valid/child_profile/basic.json'));
    ChildProfileStore(db).save(child);
    rx = Prescription.fromJson(
        readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));
    stages = RecordingStageController();
  });

  tearDown(() => db.close());

  Kernel boot() => Kernel(
      database: db,
      ledger: ledger,
      clock: clock,
      validator: validator,
      stageController: stages);

  ({SessionEngine engine, GeometryService geometry}) newEngine(Kernel k,
      {int minutes = 20}) {
    final geometry = GeometryService(geometryConst, device);
    final engine = SessionEngine(
      config: SessionConfig(
        sessionId: newId(),
        childId: child.id,
        prescription: rx,
        contrastState: const ContrastState(
            date: '2027-01-12',
            fellowContrastPercent: 20,
            previousPercent: null,
            policyType: 'ramp',
            reason: ContrastReason.initial,
            qualifyingMinutesObserved: null),
        geometry: geometry,
        plannedMinutes: minutes,
        amblyopicEye: child.amblyopicEye,
        leftFilter: 'red',
        rightFilter: 'cyan',
        viewportWidthPx: 2532,
        viewportHeightPx: 1170,
        targetFps: 60,
        deviceId: 'dev_1',
        appVersion: coreVersion,
      ),
      driver: FakeDriver(),
      clock: clock,
      sink: k,
    );
    return (engine: engine, geometry: geometry);
  }

  /// A child at [distanceCm] looking at [target] (identity-like features).
  FaceObservation look(double distanceCm, ({double x, double y}) target,
          {double confidence = 0.9}) =>
      FaceObservation(
        tMonoMs: clock.monotonicMs(),
        facePresent: true,
        confidence: confidence,
        interpupillaryPx: 600 * ipdCmForAge(5) / distanceCm,
        irisOffsetX: 0.8 * (target.x - 0.5),
        irisOffsetY: 0.6 * (target.y - 0.5),
        headYawDeg: 0,
        headPitchDeg: 0,
      );

  /// One second of camera frames at 30 Hz, then one engine tick.
  Future<void> second(SessionEngine engine, HandCamera camera,
      FaceObservation Function() frame) async {
    for (var i = 0; i < 30; i++) {
      clock.advance(const Duration(milliseconds: 33));
      await camera.emit(frame());
    }
    clock.advance(const Duration(milliseconds: 10));
    await engine.tick(EngineStatsSample(
        playbackPositionMs:
            engine.sessionJson()['elapsedSeconds'] as int? ?? 0));
    await engine.checkDistance();
  }

  test(
      'F4 feeds dose, distance and blur through the Kernel into a real session',
      () async {
    final k = boot();
    final camera = HandCamera();
    final f4 = F4GazeFeature(source: camera);
    await k.loadFeatures([f4]);
    expect(k.featureById('f4_gaze')!.status, FeatureStatus.enabled);
    expect(k.capabilities.providerOf(Capability.gaze)!.ownerId, 'f4_gaze');
    expect(k.sensors.pxPerDeg, isNull, reason: 'no session yet');

    // F4's blur spec is the Core's geometry file.
    const spec = BlurSpec();
    expect(spec.radiusDeg, geometryConst.blur.radiusDeg);
    expect(spec.sigmaDeg, geometryConst.blur.sigmaDeg);
    expect(spec.featherDeg, geometryConst.blur.edgeFeatherDeg);
    expect(spec.minRadiusPx, geometryConst.blur.minRadiusPx);

    final s = newEngine(k);
    await s.engine.start();
    k.sensors.attach(s.engine);
    expect(k.sensors.pxPerDeg, closeTo(109.97, 0.01));
    await f4.beginSession(const GazeSessionConfig(
        childAgeYears: 5, viewportWidthPx: 2532, viewportHeightPx: 1170));
    final calibration = f4.calibrate(durationMs: 20000);
    final startMono = clock.monotonicMs();
    while (clock.monotonicMs() - startMono <= 20100) {
      clock.advance(const Duration(milliseconds: 33));
      await camera.emit(
          look(35, butterflyAt((clock.monotonicMs() - startMono) / 1000)));
    }
    final accuracy = await calibration;
    expect(accuracy, isNotNull);
    expect(f4.mode, AttentionMode.gaze);

    // Three attentive seconds looking at the centre.
    for (var i = 0; i < 3; i++) {
      await second(s.engine, camera, () => look(35, (x: 0.5, y: 0.5)));
    }

    // The blur stage holds the Core's own parameters for that gaze.
    final blur = stages.enabled[StageId.fixationBlur];
    expect(blur, isNotNull, reason: 'enabled while gaze is on screen');
    final ppd = s.geometry.pxPerDeg;
    final core = BlurStageParams(
            enabled: true,
            centerX: 0.5,
            centerY: 0.5,
            radiusPx: geometryConst.blur.radiusDeg * ppd,
            sigmaPx: geometryConst.blur.sigmaDeg * ppd,
            featherPx: geometryConst.blur.edgeFeatherDeg * ppd)
        .toJson();
    expect((blur!['radiusPx']! as num).toDouble(),
        closeTo((core['radiusPx']! as num).toDouble(), 1e-6));
    expect((blur['sigmaPx']! as num).toDouble(),
        closeTo((core['sigmaPx']! as num).toDouble(), 1e-6));
    expect((blur['featherPx']! as num).toDouble(),
        closeTo((core['featherPx']! as num).toDouble(), 1e-6));
    expect(blur.keys.toSet(), core.keys.toSet());

    // One second looking away, one with no face: the dose stops and so
    // does the blur.
    await second(s.engine, camera, () => look(35, (x: 1.8, y: 0.5)));
    await second(
        s.engine, camera, () => FaceObservation.noFace(clock.monotonicMs()));
    expect(stages.enabled.containsKey(StageId.fixationBlur), isFalse);
    await ledger.flush();
    final ticks = ledger
        .allEvents()
        .where((e) => e.type == EventType.sessionTick)
        .toList();
    expect(ticks.length, 5);
    expect(ticks.map((t) => t.payload['attentive']),
        [true, true, true, false, false]);
    expect(ticks.map((t) => t.payload['facePresent']),
        [true, true, true, true, false]);
    expect(ticks.map((t) => t.payload['gazeOnScreen']),
        [true, true, true, false, null]);
    expect((ticks.first.payload['distanceCm']! as num).toDouble(),
        closeTo(35, 0.5));
    expect(ticks.first.payload['distanceInRange'], isTrue);
    expect(k.sensors.attentionCount, greaterThan(5 * 30));

    // The child leans in to 25 cm: geometry moves, GeometryChanged is
    // ledgered as measured, context.geometry follows, so does the blur.
    final ppdBefore = k.sensors.pxPerDeg!;
    for (var i = 0; i < 4; i++) {
      await second(s.engine, camera, () => look(25, (x: 0.5, y: 0.5)));
    }
    await ledger.flush();
    expect(s.geometry.distanceCm, closeTo(25, 1.0));
    expect(s.geometry.source, DistanceSource.measured);
    final changed = ledger
        .allEvents()
        .where((e) => e.type == EventType.geometryChanged)
        .toList();
    expect(changed, isNotEmpty);
    expect(changed.last.payload['distanceSource'], 'measured');
    expect((changed.last.payload['distanceCm']! as num).toDouble(),
        closeTo(25, 1.0));
    expect(k.sensors.pxPerDeg!, lessThan(ppdBefore * 0.8));
    final blurNow = stages.enabled[StageId.fixationBlur]!;
    // Within one frame of smoothing lag (the blur updates at most every
    // 33 ms, the distance every frame).
    expect((blurNow['radiusPx']! as num).toDouble(),
        closeTo(geometryConst.blur.radiusDeg * k.sensors.pxPerDeg!, 0.5));

    // Too far away (60 cm, outside 17 to 44.4). The smoothed distance
    // leaves the range after about two seconds; 30 seconds later the Core
    // pauses the block.
    for (var i = 0; i < 36 && s.engine.state == SessionState.playing; i++) {
      await second(s.engine, camera, () => look(60, (x: 0.5, y: 0.5)));
    }
    expect(s.engine.state, SessionState.paused);
    await ledger.flush();
    final paused = ledger
        .allEvents()
        .where((e) => e.type == EventType.sessionPaused)
        .toList();
    expect(paused.single.payload['cause'], 'distanceOutOfRange');
    expect(stages.enabled.containsKey(StageId.fixationBlur), isTrue,
        reason: 'the shell disables stages on pause; F4 keeps following');

    await f4.endSession();
    expect(stages.enabled.containsKey(StageId.fixationBlur), isFalse);
    k.sensors.detach();
    await s.engine.end(EndReason.parentStopped);
    await k.shutdown();
    expect(ledger.verify().integrity, LedgerIntegrity.ok);
    for (final r in ledger.allEvents()) {
      expect(validator.validateDocument('ledger_event.schema.json', r.toJson()),
          isEmpty);
    }
  });

  test(
      'the kill switch removes F4 from the dose; undeclared hook use is disabled',
      () async {
    final k = boot();
    final camera = HandCamera();
    final f4 = F4GazeFeature(source: camera);
    final rogue = _RogueFeature();
    await k.loadFeatures([f4, rogue]);
    expect(k.featureById('rogue')!.status, FeatureStatus.disabled);
    expect(k.featureById('rogue')!.disableReason,
        DisableReason.undeclaredExtension);

    final s = newEngine(k);
    await s.engine.start();
    k.sensors.attach(s.engine);
    await f4.beginSession(const GazeSessionConfig(
        childAgeYears: 5, viewportWidthPx: 2532, viewportHeightPx: 1170));
    await second(s.engine, camera, () => look(35, (x: 0.5, y: 0.5)));
    k.setKillSwitch('f4_gaze', enabled: false);
    await Future<void>.delayed(Duration.zero);
    await second(s.engine, camera, () => look(35, (x: 0.5, y: 0.5)));
    await ledger.flush();
    final ticks = ledger
        .allEvents()
        .where((e) => e.type == EventType.sessionTick)
        .toList();
    expect(ticks.map((t) => t.payload['attentive']), [true, null]);
    expect(ticks.last.payload['facePresent'], isNull);
    expect(k.sensors.attentionCount, 30);
    k.sensors.detach();
    await s.engine.end(EndReason.parentStopped);
    await k.shutdown();
    expect(ledger.verify().integrity, LedgerIntegrity.ok);
  });
}

/// Declares nothing and reaches for the dose hook anyway.
final class _RogueFeature implements Feature {
  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'rogue',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Rogue',
        description: 'Uses undeclared extension points.',
        extensionPoints: const <ExtensionPoint>{},
        publishes: const <EventType>{},
        subscribes: const <EventType>{},
        stages: const <StageId>{},
        capabilitiesProvided: const <Capability>{},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: false,
        childFacing: false,
        schemaVersion: 1,
      );
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}
  @override
  void register(FeatureRegistry registry, FeatureContext context) =>
      registry.provideAttention(const Stream.empty());
  @override
  Future<void> dispose() async {}
}
