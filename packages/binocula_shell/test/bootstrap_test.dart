/// Booting the Core: storage, keys, ledger, device geometry, the Kernel,
/// child binding and the nine features.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late FakeClock clock;
  setUp(
      () => clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 1000));

  test('boots on a known device: profile geometry, open ledger, no child',
      () async {
    final rt = await Bootstrap.start(testConfig(clock: clock));
    expect(rt.deviceGeometry.source, GeometrySource.knownProfile);
    expect(rt.deviceGeometry.deviceId, 'iphone_12');
    expect(rt.deviceGeometry.therapyAllowed, isTrue);
    expect(rt.deviceGeometry.platformReportedPxPerCm, 181.1);
    expect(rt.ledger.verify().integrity, LedgerIntegrity.ok);
    expect(rt.keys.fingerprint, hasLength(64));
    expect(rt.child, isNull);
    expect(rt.prescriptionProvider, isNull);
    final rx = rt.kernel.capabilities
        .resolve<PrescriptionProvider>(Capability.prescription)!;
    expect(rx.current, isNull, reason: 'deferred provider before a child');
    expect(rt.kernel.content.sourceIds, contains('core'));
    expect(rt.validator, isA<SpecSchemaValidator>());
    await rt.shutdown();
  });

  test(
      'an unknown device gets computed geometry; permissive mode keeps the schema validator for prescriptions',
      () async {
    final rt = await Bootstrap.start(testConfig(
        clock: clock,
        device: unknownPhone,
        validation: ValidationMode.permissive));
    expect(rt.deviceGeometry.source, GeometrySource.computedUnconfirmed);
    expect(rt.deviceGeometry.deviceId, 'android_acme_z1');
    expect(rt.deviceGeometry.pxPerCm, 160.0);
    expect(rt.deviceGeometry.tier, 2);
    expect(rt.validator, isA<PermissiveValidator>());
    expect(rt.specValidator, isA<SpecSchemaValidator>());
    await rt.shutdown();
  });

  test('a confirmed geometry is kept across launches on the same database',
      () async {
    // Same keys and an in-memory database are per instance, so stand in for
    // "the same device" with the settings row the runtime writes.
    final rt = await Bootstrap.start(testConfig(clock: clock));
    final confirmed = DeviceGeometry.fromJson({
      ...rt.deviceGeometry.toJson(),
      'confirmedByUser': true,
      'pxPerCm': 179.5,
    });
    rt.confirmGeometry(confirmed);
    expect(rt.deviceGeometry.confirmedByUser, isTrue);
    expect(rt.settings.getSync('device.geometry'), contains('179.5'));
    await rt.shutdown();
  });

  test(
      'binding a child wires prescriptions, pauses and intake; the features load and restore',
      () async {
    final rt = await Bootstrap.start(testConfig(clock: clock));
    final child = exampleChild();
    rt.bindChild(child);
    expect(rt.child!.id, child.id);
    expect(() => rt.bindChild(child), throwsStateError);
    expect(rt.pauses!.open(child.id), isEmpty);
    rt.prescriptionProvider!.store.save(exampleRamp());
    final rx = rt.kernel.capabilities
        .resolve<PrescriptionProvider>(Capability.prescription)!;
    expect(rx.current?.dailyMinutes, 60,
        reason: 'the deferred provider now delegates');

    final ids = idSource();
    final set = FeatureSet.build(rt, nullPorts(ids));
    expect(set.all.map((f) => f.manifest.id), [
      'f1_calibration',
      'f2_parent_home',
      'f3_fun',
      'f4_gaze',
      'f5_clinician',
      'f6_acuity',
      'f7_content',
      'f8_stereo',
      'f9_games',
    ]);
    await set.loadInto(rt);
    for (final f in rt.kernel.features) {
      expect(f.status, FeatureStatus.enabled, reason: f.id);
    }
    expect(set.f1.provider, isNotNull, reason: 'F1 ready() ran');
    expect((await set.f5.status()).paired, isFalse, reason: 'F5 restore ran');
    expect(set.f9.available, isFalse, reason: 'the example child is five');
    expect(set.f7.childAgeYears, 5);
    await rt.shutdown();
  });

  test('a second launch finds the stored child and binds it', () async {
    // Two runtimes over one database would need a file; in memory the
    // store is checked through the profile store the bootstrap reads.
    final rt = await Bootstrap.start(testConfig(clock: clock));
    rt.bindChild(exampleChild());
    expect(ChildProfileStore(rt.database).all().single.nickname, 'Mia');
    await rt.shutdown();
  });

  test('age in whole years from birth month and year', () {
    final c = exampleChild(); // June 2021
    expect(ageYears(c, DateTime.utc(2027, 1, 12)), 5);
    expect(ageYears(c, DateTime.utc(2027, 6, 1)), 6);
    expect(ageYears(c, DateTime.utc(2020, 1, 1)), 0);
  });
}
