/// Safety pauses and the therapy gate: pauses persist from events, the
/// clinician-only rule, the gate's reasons, and the prescription store and
/// provider with its PrescriptionUpdated publishing.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';
const String child = 'c0ffee00-0000-4000-8000-000000000001';
const String pauseA = '7a2d1d3e-0000-4000-8000-00000000c001';
const String pauseB = '7a2d1d3e-0000-4000-8000-00000000c002';

void main() {
  late CoreDatabase db;
  late FakeClock clock;
  late Ledger ledger;
  late Kernel kernel;
  late SafetyPauseRegistry pauses;

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 1000);
    ledger = Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
    await ledger.open();
    kernel = Kernel(database: db, ledger: ledger, clock: clock);
    final profile = ChildProfile.fromJson(
        readJson('Specs/schemas/examples/valid/child_profile/basic.json'));
    ChildProfileStore(db).save(profile);
    expect(
        SpecSchemas.instance.validate('child_profile.schema.json',
            ChildProfileStore(db).byId(child)!.toJson()),
        isEmpty);
    pauses = SafetyPauseRegistry(db, childIdFor: (_) => child)..attach(kernel);
  });

  tearDown(() => db.close());

  test('raise and clear persist with schema-valid rows', () {
    kernel.record(EventType.safetyPauseRaised, {
      'pauseId': pauseA,
      'raisedBy': 'parent',
      'reason': 'doubleVision',
      'note': 'saw two'
    });
    expect(pauses.hasOpen(child), isTrue);
    final open = pauses.open(child).single;
    expect(open.reason, 'doubleVision');
    expect(open.requiresClinician, isFalse);
    expect(
        SpecSchemas.instance
            .validate('safety_pause.schema.json', open.toJson()),
        isEmpty);
    clock.advance(const Duration(hours: 2));
    kernel.record(EventType.safetyPauseCleared,
        {'pauseId': pauseA, 'clearedBy': 'parent'});
    expect(pauses.hasOpen(child), isFalse);
    final closed = pauses.byId(pauseA)!;
    expect(closed.clearedBy, 'parent');
    expect(closed.clearedAt, '2027-01-12T17:00:00.000Z');
    expect(
        SpecSchemas.instance
            .validate('safety_pause.schema.json', closed.toJson()),
        isEmpty);
    // Clearing again or clearing an unknown id changes nothing.
    kernel.record(EventType.safetyPauseCleared,
        {'pauseId': pauseA, 'clearedBy': 'clinician'});
    kernel.record(EventType.safetyPauseCleared,
        {'pauseId': pauseB, 'clearedBy': 'clinician'});
    expect(pauses.byId(pauseA)!.clearedBy, 'parent');
    expect(pauses.all(child).length, 1);
  });

  test('a system acuityDrop pause needs a clinician to clear', () {
    kernel.record(EventType.safetyPauseRaised,
        {'pauseId': pauseB, 'raisedBy': 'system', 'reason': 'acuityDrop'});
    expect(pauses.byId(pauseB)!.requiresClinician, isTrue);
    kernel.record(EventType.safetyPauseCleared,
        {'pauseId': pauseB, 'clearedBy': 'parent'});
    expect(pauses.hasOpen(child), isTrue);
    kernel.record(EventType.safetyPauseCleared,
        {'pauseId': pauseB, 'clearedBy': 'clinician'});
    expect(pauses.hasOpen(child), isFalse);
  });

  test('the therapy gate lists every block', () {
    final rx = Prescription.fromJson(
        readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));
    expect(
        checkTherapyGate(
                childId: child,
                today: '2027-01-12',
                prescription: rx,
                pauses: pauses,
                deviceTherapyAllowed: true)
            .allowed,
        isTrue);
    kernel.record(EventType.safetyPauseRaised,
        {'pauseId': pauseA, 'raisedBy': 'parent', 'reason': 'headache'});
    final r = checkTherapyGate(
        childId: child,
        today: '2027-03-01',
        prescription: rx,
        pauses: pauses,
        deviceTherapyAllowed: false);
    expect(r.allowed, isFalse);
    expect(
        r.blocks,
        containsAll([
          TherapyBlock.deviceNotAllowed,
          TherapyBlock.followUpOverdue,
          TherapyBlock.safetyPauseOpen
        ]));
    expect(r.openPauses.single.id, pauseA);
    expect(
        checkTherapyGate(
                childId: child,
                today: '2027-01-12',
                prescription: null,
                pauses: pauses,
                deviceTherapyAllowed: true)
            .blocks,
        containsAll(
            [TherapyBlock.noPrescription, TherapyBlock.safetyPauseOpen]));
    // Another child has no pauses: only the date blocks.
    expect(
        checkTherapyGate(
                childId: 'other-child',
                today: '2026-12-01',
                prescription: rx,
                pauses: pauses,
                deviceTherapyAllowed: true)
            .blocks,
        [TherapyBlock.prescriptionNotValidToday]);
  });

  test(
      'prescription store finds the one in force; provider publishes and summarises',
      () async {
    final store = PrescriptionStore(db);
    final settings = NamespacedStore(db, coreNamespace);
    final provider = LocalPrescriptionProvider(store, settings,
        childId: child, today: () => '2027-02-01', sink: kernel);
    expect(provider.current, isNull);
    final changes = <PrescriptionSummary>[];
    final sub = provider.changes.listen(changes.add);
    final a = Prescription.fromJson(
        readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));
    provider.save(a);
    final b = Prescription.fromJson({
      ...readJson(
          'Specs/schemas/examples/valid/prescription/clinician_fixed.json'),
      'validFrom': '2027-01-20',
      'dailyMinutes': 45
    });
    provider.save(b);
    await Future<void>.delayed(Duration.zero);
    expect(provider.current!.id, b.id,
        reason: 'latest validFrom not after today wins');
    expect(provider.current!.dailyMinutes, 45);
    expect(provider.current!.weeklyMinutes, 45 * 6);
    expect(changes.map((s) => s.id), [a.id, b.id]);
    expect(store.currentFor(child, '2027-01-15')!.id, a.id);
    expect(store.byId(b.id)!.source, 'clinician');
    await ledger.flush();
    final rows = ledger
        .allEvents()
        .where((e) => e.type == EventType.prescriptionUpdated)
        .toList();
    expect(rows.length, 2);
    expect(rows.last.payload['previousPrescriptionId'], a.id);
    for (final r in rows) {
      expect(
          SpecSchemas.instance.validate('ledger_event.schema.json', r.toJson()),
          isEmpty);
    }
    expect(provider.isAcknowledged(b.id), isFalse);
    await provider.acknowledge(b.id);
    expect(provider.isAcknowledged(b.id), isTrue);
    expect(PrescriptionSummary.fromJson(provider.current!.toJson()).toJson(),
        provider.current!.toJson());
    await sub.cancel();
    await provider.dispose();
  });
}
