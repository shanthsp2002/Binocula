/// F8 Stereo Viewer inside the Core Kernel.
///
/// Proves: the Kernel serves the `splitStereo` encoder from F8 for the
/// device's real screen; a Core session runs in that mode with the
/// encoder reaching the driver and the ledger, validated against the
/// engine-parameter and event schemas; the geometry uses the viewer's
/// apparent distance; without a chosen viewer the Kernel serves no
/// encoder and the engine refuses to start in the mode; the kill switch
/// removes the mode.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f8_stereo/f8_stereo.dart';
import 'package:test/test.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';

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

final class RecordingDriver implements RenderDriver {
  int next = 1;
  final List<Map<String, Object?>> params = <Map<String, Object?>>[];
  @override
  Future<int> uploadMask(Uint8List rg8,
          {required int widthPx, required int heightPx}) async =>
      next++;
  @override
  void setParams(Map<String, Object?> paramsJson) => params.add(paramsJson);
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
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
  late DisplayProfile profile;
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
    profile = profiles.byId('iphone_12')!;
    device = DeviceGeometry.fromProfile(profile,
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
  });

  tearDown(() => db.close());

  test(
      'a session in splitStereo uses the viewer encoder and distance; no viewer, no mode',
      () async {
    final k = Kernel(
        database: db, ledger: ledger, clock: clock, validator: validator);
    final f8 = F8StereoFeature(childAgeYears: 6);
    await k.loadFeatures([f8]);
    expect(k.featureById('f8_stereo')!.status, FeatureStatus.enabled);
    expect(k.displayModes.modes, ['anaglyph', 'splitStereo']);
    expect(k.capabilities.providerOf(Capability.splitStereoEncoder)!.ownerId,
        'f8_stereo');

    final px = profile.landscapePx;
    final request = EncoderRequest(
        viewportWidthPx: px[0],
        viewportHeightPx: px[1],
        pxPerCm: device.pxPerCm,
        amblyopicEye: child.amblyopicEye);

    // Before setup: the Kernel serves no encoder and the engine refuses.
    expect(k.displayModes.encoderFor('splitStereo', request), isNull);
    expect(f8.setup(request, phoneWidthCm: profile.widthCm).readiness.blocks,
        [StereoBlock.noViewer]);

    await f8.setViewer('adjustable_generic');
    await f8.setChildIpdMm(58);
    final setup = f8.setup(request, phoneWidthCm: profile.widthCm);
    expect(setup.readiness.ready, isTrue);
    final encoder = k.displayModes.encoderFor('splitStereo', request)!;
    expect(encoder, isA<SplitStereoParams>());
    expect((encoder as SplitStereoParams).ipdPx,
        closeTo(6.2 * device.pxPerCm, 1e-9));
    expect(encoder.toJson(), setup.encoder);

    // Geometry at the viewer's apparent distance: masks are sized for it
    // and the flat-screen distance range no longer applies.
    final geometry = GeometryService(
        geometryConst, device.inViewer(distanceCm: setup.effectiveDistanceCm!));
    expect(geometry.distanceCm, 4.5);
    expect(geometry.inRange, isTrue);
    expect(GeometryService(geometryConst, device).inRange, isTrue);
    expect(device.allowedDistanceCm[0], greaterThan(4.5),
        reason: 'the flat-screen range would have excluded it');
    expect(geometry.pxPerDeg, closeTo(pxPerDegAt(device.pxPerCm, 4.5), 1e-9));

    final driver = RecordingDriver();
    SessionEngine engine({required EncoderParams? enc, required String mode}) =>
        SessionEngine(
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
            plannedMinutes: setup.readiness.rules.maxContinuousMinutes,
            amblyopicEye: child.amblyopicEye,
            leftFilter: 'red',
            rightFilter: 'cyan',
            viewportWidthPx: 64,
            viewportHeightPx: 36,
            targetFps: 60,
            deviceId: 'dev_1',
            appVersion: coreVersion,
            displayMode: mode,
            encoder: enc,
          ),
          driver: driver,
          clock: clock,
          sink: k,
        );

    final e = engine(enc: encoder, mode: 'splitStereo');
    await e.start();
    for (var i = 0; i < 60; i++) {
      clock.advance(const Duration(seconds: 1));
      await e.tick(EngineStatsSample(playbackPositionMs: (i + 1) * 1000));
    }
    await e.end(EndReason.parentStopped);
    await k.bus.drain();
    final enc =
        (driver.params.first['encoder']! as Map).cast<String, Object?>();
    expect(enc['type'], 'splitStereo');
    expect(enc['lensDistortion'], [0.2, 0.1]);
    for (final p in driver.params) {
      expect(
          validator.validateDocument('engine_params.schema.json', p), isEmpty);
    }

    await ledger.flush();
    final events = ledger.allEvents();
    final started =
        events.where((r) => r.type == EventType.sessionStarted).single;
    expect(started.payload['displayMode'], 'splitStereo');
    expect(started.payload['distanceCm'], 4.5);
    expect(started.payload['distanceSource'], 'profileDefault');
    expect(started.payload['plannedMinutes'], 15);
    for (final r in events) {
      expect(validator.validateEvent(r.type, r.payload), isEmpty);
    }
    expect(ledger.verify().integrity, LedgerIntegrity.ok);

    // Kill switch: the mode is gone and a split-stereo session cannot start.
    k.setKillSwitch('f8_stereo', enabled: false);
    expect(k.displayModes.modes, ['anaglyph']);
    final fallback = k.displayModes.encoderFor('splitStereo', request);
    expect(fallback, isNull);
    expect(() => engine(enc: fallback, mode: 'splitStereo').start(),
        throwsStateError);
    final anaglyph = engine(enc: null, mode: 'anaglyph');
    await anaglyph.start();
    expect((driver.params.last['encoder']! as Map)['type'], 'anaglyph');
    await anaglyph.end(EndReason.parentStopped);
    await k.shutdown();
  });
}
