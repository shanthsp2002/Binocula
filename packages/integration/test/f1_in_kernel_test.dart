/// F1 Calibration inside the real Kernel: the feature loads, provides the
/// `calibrationMatrix` capability (replacing the Core's identity default),
/// a completed calibration is ledgered as a `CalibrationUpdated` row with
/// the feature as source, and a second launch over the same database starts
/// from the stored record. Also: with F1 absent the Core default stands, and
/// the Core's session uses the calibration's matrix, filters and brightness.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f1_calibration/f1_calibration.dart';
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
  final List<Map<String, Object?>> params = <Map<String, Object?>>[];
  int next = 1;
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

  setUpAll(() {
    final dir = Directory('${repoRoot().path}/Specs/schemas');
    validator = SpecSchemaValidator({
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('.schema.json'))
          f.uri.pathSegments.last:
              readJson('Specs/schemas/${f.uri.pathSegments.last}'),
    });
  });

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 100000);
    ledger = Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
    await ledger.open();
  });

  tearDown(() => db.close());

  Kernel kernel() => Kernel(
        database: db,
        ledger: ledger,
        clock: clock,
        validator: validator,
        coreDefaults: <Capability, Object>{
          Capability.calibrationMatrix:
              CalibrationProvider(DisplayCalibration.defaults('dev_1')),
        },
      );

  Future<DisplayCalibration> calibrate(F1CalibrationFeature f) async {
    final flow = f.startCalibration(
        platformPxPerCm: 180,
        defaultBrightnessFraction: 0.24,
        targetDistanceCm: 35)
      ..chooseGlasses('red_cyan_standard');
    flow.submitPatch(thresholdFromLeak(0.05));
    flow.submitPatch(thresholdFromLeak(0.02));
    flow.submitPatch(thresholdFromLeak(0.08));
    flow.skipVerification();
    flow.submitBrightness(0.3);
    flow.submitScreenOutline(170 * cardWidthCm);
    flow.acknowledgeDistance();
    return f.complete(flow);
  }

  test('without F1 the Core default identity matrix is in force', () async {
    final k = kernel();
    await k.loadFeatures(const <Feature>[]);
    final p = k.capabilities
        .resolve<CalibrationMatrixProvider>(Capability.calibrationMatrix)!;
    expect(p.current, identityMatrix3);
    expect(k.capabilities.providerOf(Capability.calibrationMatrix)!.ownerId,
        'core');
  });

  test('F1 loads, provides the capability and ledgers a valid event', () async {
    final k = kernel();
    final f1 = F1CalibrationFeature(deviceId: 'dev_1');
    await k.loadFeatures([f1]);
    await f1.ready();
    expect(k.featureById('f1_calibration')!.status, FeatureStatus.enabled);
    expect(k.capabilities.providerOf(Capability.calibrationMatrix)!.ownerId,
        'f1_calibration');
    expect(db.versionOf('f_f1_calibration'), f1SchemaVersion);

    final record = await calibrate(f1);
    await k.bus.drain();
    await ledger.flush();
    final rows = ledger.allEvents();
    expect(rows.length, 1);
    expect(rows.single.type, EventType.calibrationUpdated);
    expect(rows.single.source, 'f1_calibration');
    expect(rows.single.payload['glassesModel'], 'red_cyan_standard');
    expect(ledger.verify().integrity, LedgerIntegrity.ok);

    final p = k.capabilities
        .resolve<CalibrationMatrixProvider>(Capability.calibrationMatrix)!;
    expect(p.current, record.crosstalkMatrix);
    expect(p.calibration.measuredPxPerCm, closeTo(170, 1e-9));
    await k.shutdown();

    // Second launch over the same database.
    final k2 = kernel();
    final again = F1CalibrationFeature(deviceId: 'dev_1');
    await k2.loadFeatures([again]);
    await again.ready();
    final p2 = k2.capabilities
        .resolve<CalibrationMatrixProvider>(Capability.calibrationMatrix)!;
    expect(p2.current, record.crosstalkMatrix);
    expect(p2.calibration.calibratedAt, record.calibratedAt);
    expect(k2.featureStates.read('f1_calibration')!.enabled, isTrue);
  });

  test(
      'a session built from the calibration carries its matrix, filters and brightness',
      () async {
    final k = kernel();
    final f1 = F1CalibrationFeature(deviceId: 'dev_1');
    await k.loadFeatures([f1]);
    await f1.ready();
    final cal = await calibrate(f1);

    final geometryConst = TherapyGeometry.fromJson(
        readJson('Specs/devices/therapy_geometry.json'));
    final profiles = DisplayProfiles.fromJson(
        readJson('Specs/devices/display_profiles.json'));
    final device = DeviceGeometry.fromProfile(profiles.byId('iphone_12')!,
        deviceId: 'dev_1',
        geometryVersion: geometryConst.version,
        updatedAt: '2027-01-12T16:00:00.000Z');
    final rx = Prescription.fromJson(
        readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));
    final driver = FakeDriver();
    final engine = SessionEngine(
      config: SessionConfig(
        sessionId: '7a2d1d3e-0000-4000-8000-00000000abcd',
        childId: rx.childId,
        prescription: rx,
        contrastState: const ContrastState(
            date: '2027-01-12',
            fellowContrastPercent: 20,
            previousPercent: null,
            policyType: 'ramp',
            reason: ContrastReason.initial,
            qualifyingMinutesObserved: null),
        geometry: GeometryService(geometryConst, device),
        plannedMinutes: 1,
        amblyopicEye: 'right',
        leftFilter: cal.leftFilter.name,
        rightFilter: cal.rightFilter.name,
        viewportWidthPx: 64,
        viewportHeightPx: 36,
        targetFps: 60,
        deviceId: 'dev_1',
        appVersion: coreVersion,
        calibrationMatrix: cal.crosstalkMatrix,
        brightnessFraction: cal.brightnessFraction,
      ),
      driver: driver,
      clock: clock,
      sink: k,
    );
    await engine.start();
    final params = driver.params.first;
    final encoder = params['encoder']! as Map<String, Object?>;
    expect(encoder['calibrationMatrix'], cal.crosstalkMatrix);
    expect(encoder['amblyopicChannel'], 'cyan',
        reason: 'right eye behind the cyan filter');
    expect(params['brightnessFraction'], 0.3);
    await engine.end(EndReason.parentStopped);
    await k.shutdown();
    expect(
        ledger.allEvents().map((e) => e.type),
        containsAll([
          EventType.calibrationUpdated,
          EventType.sessionStarted,
          EventType.sessionEnded
        ]));
  });
}
