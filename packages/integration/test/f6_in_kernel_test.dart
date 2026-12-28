/// F6 Home Acuity Check inside the Core Kernel, beside F2.
///
/// Proves: optotypes are sized with the same pixels per degree the Core's
/// geometry computes for the device; a fellow-eye loss of two or more
/// lines raises a system `acuityDrop` pause that blocks the therapy gate,
/// that F2 lists but cannot clear, and that only a clinician's clear
/// releases; an amblyopic-eye loss is reported but does not block; every
/// event is ledgered and schema-valid.
library;

import 'dart:convert';
import 'dart:io';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f2_parent_home/f2_parent_home.dart';
import 'package:f6_acuity/f6_acuity.dart';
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

/// Answers every symbol correctly down to [trueLogMar], then wrongly.
final class StepChild {
  StepChild(this.trueLogMar, this.set);
  final double trueLogMar;
  final SymbolSet set;
  String answer(OptotypeSpec spec) {
    final shown = spec.symbols.single;
    if (spec.logMar >= trueLogMar - 1e-9) return shown;
    return set.symbols.firstWhere((s) => s != shown);
  }
}

void main() {
  late SpecSchemaValidator validator;
  late CoreDatabase db;
  late FakeClock clock;
  late Ledger ledger;
  late ChildProfile child;
  late TherapyGeometry geometryConst;
  late DeviceGeometry device;
  late Prescription rx;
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
  });

  tearDown(() => db.close());

  ({
    Kernel kernel,
    LocalPrescriptionProvider rxProvider,
    SafetyPauseRegistry pauses
  }) boot() {
    final provider = LocalPrescriptionProvider(
        PrescriptionStore(db), NamespacedStore(db, coreNamespace),
        childId: child.id, today: () => formatDay(clock.now()));
    final k = Kernel(
      database: db,
      ledger: ledger,
      clock: clock,
      validator: validator,
      coreDefaults: <Capability, Object>{Capability.prescription: provider},
    );
    provider.sink = k;
    final pauses = SafetyPauseRegistry(db, childIdFor: (_) => child.id)
      ..attach(k);
    return (kernel: k, rxProvider: provider, pauses: pauses);
  }

  /// Runs a check with a child reading to [fellow] and [ambly] logMAR.
  Future<AcuityOutcome> runCheck(F6AcuityFeature f6,
      {required double fellow, required double ambly}) async {
    final c = f6.startCheck(AcuityCheckConfig(
        pxPerCm: device.pxPerCm, testDistanceCm: 40, childAgeYears: 5));
    final children = {
      f6.fellowEye: StepChild(fellow, c.config.symbolSet),
      f6.amblyopicEye: StepChild(ambly, c.config.symbolSet),
    };
    while (!c.done) {
      final p = c.next();
      if (p == null) break;
      c.answer(children[c.eyeTest.eye]!.answer(p.spec));
    }
    return f6.complete(c);
  }

  test('optotypes use the Core geometry pixels per degree for the device',
      () async {
    final b = boot();
    final f6 = F6AcuityFeature(newId: newId, amblyopicEye: child.amblyopicEye);
    await b.kernel.loadFeatures([f6]);
    final c = f6.startCheck(AcuityCheckConfig(
        pxPerCm: device.pxPerCm, testDistanceCm: 40, childAgeYears: 4));
    final geometry = GeometryService(geometryConst, device)
      ..addDistanceSample(40, 1.0, 0);
    expect(c.config.pxPerDeg, closeTo(geometry.pxPerDeg, 1e-9));
    final p = c.next()!;
    expect(p.spec.logMar, 1.0);
    // 6/60: 50 arcminutes.
    expect(p.spec.sizePx, closeTo(geometry.pxPerDeg * 50 / 60, 1e-9));
    expect(p.spec.set, SymbolSet.lea);
    expect(c.eyeTest.floorLogMar, 0.0);
    await b.kernel.shutdown();
  });

  test(
      'a fellow-eye drop blocks therapy until a clinician clears it; an amblyopic drop does not',
      () async {
    final b = boot();
    final k = b.kernel;
    final f2 = F2ParentHomeFeature(newId: newId);
    final f6 = F6AcuityFeature(newId: newId, amblyopicEye: child.amblyopicEye);
    await k.loadFeatures([f2, f6]);
    expect(k.featureById('f6_acuity')!.status, FeatureStatus.enabled);
    expect(k.capabilities.providerOf(Capability.acuityCheck)!.ownerId,
        'f6_acuity');
    b.rxProvider.save(rx);
    TherapyGateResult gate() => checkTherapyGate(
        childId: child.id,
        today: formatDay(clock.now()),
        prescription: b.rxProvider.currentPrescription,
        pauses: b.pauses,
        deviceTherapyAllowed: true);
    expect(gate().allowed, isTrue);

    // Clinic baselines: fellow (right) 0.0, amblyopic (left) 0.4.
    expect(child.amblyopicEye, 'left');
    await f6.setClinicBaseline(Eye.right, 0.0, date: '2027-01-02');
    await f6.setClinicBaseline(Eye.left, 0.4, date: '2027-01-02');

    // Check 1: amblyopic eye two lines worse. Reported, not blocked.
    final first = await runCheck(f6, fellow: 0.0, ambly: 0.6);
    await k.bus.drain();
    expect(first.amblyopicDropLines, 2);
    expect(first.pauseId, isNull);
    expect(gate().allowed, isTrue);
    final acuity =
        k.capabilities.resolve<AcuityCheckProvider>(Capability.acuityCheck)!;
    expect(acuity.latest!.left.dropLines, 2);
    expect(acuity.latest!.right.dropLines, 0);

    // Check 2: fellow eye three lines worse. Hard alert.
    clock.advance(const Duration(days: 1));
    final second = await runCheck(f6, fellow: 0.3, ambly: 0.4);
    await k.bus.drain();
    expect(second.fellowDropLines, 3);
    expect(second.pauseId, isNotNull);
    final g = gate();
    expect(g.allowed, isFalse);
    expect(g.blocks, [TherapyBlock.safetyPauseOpen]);
    expect(g.openPauses.single.reason, 'acuityDrop');
    expect(g.openPauses.single.requiresClinician, isTrue);

    // F2 lists the pause but cannot clear it.
    final dash = await f6.status();
    expect(dash.latest!.right.logMar, closeTo(0.3, 1e-9));
    expect((await f2.dashboard(formatDay(clock.now()))).openPauseCount, 1);
    expect(await f2.clearPause(second.pauseId!), isFalse);
    expect(gate().allowed, isFalse);
    // Even a forged parent clear on the bus is ignored by the Core.
    k.record(EventType.safetyPauseCleared,
        {'pauseId': second.pauseId, 'clearedBy': 'parent'},
        source: 'f2_parent_home');
    await k.bus.drain();
    expect(gate().allowed, isFalse);
    // A clinician's clear (through F5 later) releases it.
    k.record(EventType.safetyPauseCleared, {
      'pauseId': second.pauseId,
      'clearedBy': 'clinician',
      'note': 'Seen in clinic; fellow eye stable.'
    });
    await k.bus.drain();
    expect(gate().allowed, isTrue);

    await ledger.flush();
    final events = ledger.allEvents();
    final reports =
        events.where((e) => e.type == EventType.adverseEventReported).toList();
    expect(reports.map((e) => e.payload['severity']), ['moderate', 'severe']);
    expect(reports.every((e) => e.source == 'f6_acuity'), isTrue);
    final raised =
        events.where((e) => e.type == EventType.safetyPauseRaised).single;
    expect(raised.payload['raisedBy'], 'system');
    for (final e in events) {
      expect(validator.validateEvent(e.type, e.payload), isEmpty);
    }
    expect(ledger.verify().integrity, LedgerIntegrity.ok);
    await k.shutdown();
  });
}
