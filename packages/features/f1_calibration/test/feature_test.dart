/// The feature through the Kit interfaces with test doubles: registration
/// provides the capability at defaults, completing a flow stores the record,
/// updates the provider, notifies listeners and publishes a valid event; a
/// second instance over the same store starts from the stored record; and
/// switching glasses works.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f1_calibration/f1_calibration.dart';
import 'package:test/test.dart';

import 'helpers.dart';

Future<CalibrationFlow> finishedFlow(F1CalibrationFeature f,
    {String glasses = 'red_cyan_standard', double red = 0.08}) async {
  final flow = f.startCalibration(
      platformPxPerCm: 180,
      defaultBrightnessFraction: 0.24,
      targetDistanceCm: 35)
    ..chooseGlasses(glasses);
  flow.submitPatch(thresholdFromLeak(0.05));
  flow.submitPatch(thresholdFromLeak(0.02));
  flow.submitPatch(thresholdFromLeak(red));
  flow.skipVerification();
  flow.submitBrightness(0.3);
  flow.submitScreenOutline(initialOutlineWidthPx(180));
  flow.acknowledgeDistance();
  return flow;
}

void main() {
  late MemoryStore store;
  late FakeRegistry registry;
  late FakeContext context;

  setUp(() {
    store = MemoryStore();
    registry = FakeRegistry();
    context = FakeContext(store, FixedClock(DateTime.utc(2027, 1, 12, 15)));
  });

  Future<F1CalibrationFeature> load() async {
    final f = F1CalibrationFeature(deviceId: 'dev_1');
    await f.migrate(null, store);
    f.register(registry, context);
    await f.ready();
    return f;
  }

  test('registers the capability at defaults and completes a calibration',
      () async {
    final f = await load();
    final provider = registry.provided[Capability.calibrationMatrix]!
        as CalibrationMatrixProvider;
    expect(provider.current, identityMatrix3);
    expect(provider.calibration.isMeasured, isFalse);
    expect(provider.calibration.deviceId, 'dev_1');
    final changes = <Matrix3>[];
    final sub = provider.changes.listen(changes.add);

    final flow = await finishedFlow(f);
    final r = await f.complete(flow);
    await Future<void>.delayed(Duration.zero);
    expect(provider.current, r.crosstalkMatrix);
    expect(provider.calibration.glassesModel, 'red_cyan_standard');
    expect(changes.single, r.crosstalkMatrix);
    expect(context.published.single.type, EventType.calibrationUpdated);
    final payload = context.published.single.toJson();
    expect(validateEvent('CalibrationUpdated', payload), isEmpty);
    expect(payload['deviceId'], 'dev_1');
    expect(payload['screenSizeConfirmed'], isTrue);
    expect(r.calibratedAt, '2027-01-12T15:00:00.000Z');
    expect(context.logger.lines, contains('info calibration saved'));
    await sub.cancel();
    await f.dispose();
  });

  test('a fresh instance over the same store starts from the stored record',
      () async {
    final f = await load();
    final r = await f.complete(await finishedFlow(f));
    await f.dispose();

    registry = FakeRegistry();
    final f2 = await load();
    final provider = registry.provided[Capability.calibrationMatrix]!
        as CalibrationMatrixProvider;
    expect(provider.current, r.crosstalkMatrix);
    expect(provider.calibration.toJson(), r.toJson());
    expect(f2.provider, same(provider));
    // Another device on the same store is untouched.
    final other = F1CalibrationFeature(deviceId: 'dev_2');
    await other.migrate(1, store);
    other.register(FakeRegistry(), context);
    await other.ready();
    expect(other.provider!.current, identityMatrix3);
  });

  test('switching between calibrated glasses', () async {
    final f = await load();
    final a = await f.complete(await finishedFlow(f));
    final b = await f
        .complete(await finishedFlow(f, glasses: 'red_blue_paper', red: 0.12));
    expect(f.provider!.calibration.glassesModel, 'red_blue_paper');
    expect(await f.useGlasses('red_cyan_standard'), isTrue);
    expect(f.provider!.current, a.crosstalkMatrix);
    expect(await f.useGlasses('cyan_red_standard'), isFalse);
    expect(f.provider!.current, a.crosstalkMatrix);
    expect(await f.useGlasses('red_blue_paper'), isTrue);
    expect(f.provider!.current, b.crosstalkMatrix);
  });

  test('complete refuses an unfinished flow; start refuses before register',
      () async {
    final f = await load();
    final flow = f.startCalibration(
        platformPxPerCm: 180,
        defaultBrightnessFraction: 0.24,
        targetDistanceCm: 35);
    expect(() => f.complete(flow), throwsStateError);
    final unregistered = F1CalibrationFeature(deviceId: 'x');
    expect(
        () => unregistered.startCalibration(
            platformPxPerCm: 180,
            defaultBrightnessFraction: 0.24,
            targetDistanceCm: 35),
        throwsStateError);
  });

  test('the store keeps one record per device and glasses', () async {
    final cs = CalibrationStore(store);
    expect(await cs.loadCurrent('dev_1'), isNull);
    final c = DisplayCalibration.defaults('dev_1');
    await cs.save(c);
    expect((await cs.loadCurrent('dev_1'))!.glassesModel, 'default');
    expect(await cs.load('dev_1', 'red_cyan_standard'), isNull);
    expect(await cs.setCurrent('dev_1', 'red_cyan_standard'), isFalse);
  });
}
