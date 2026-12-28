/// `PrescriptionIntake`: only a schema-valid, clinician-signed document
/// whose Ed25519 signature verifies against the provider's key for
/// `signedBy` reaches the Core prescription store (requirement S7).
library;

import 'dart:io';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:cryptography/cryptography.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

/// A prescription provider that hands out whatever the test gives it.
final class _Source implements PrescriptionProvider, PrescriptionSource {
  final Map<String, Map<String, Object?>> docs =
      <String, Map<String, Object?>>{};
  final Map<String, List<int>> keys = <String, List<int>>{};
  @override
  PrescriptionSummary? get current => null;
  @override
  Stream<PrescriptionSummary> get changes => const Stream.empty();
  @override
  Future<void> acknowledge(String id) async {}
  @override
  Future<Map<String, Object?>?> document(String id) async => docs[id];
  @override
  Future<List<int>?> publicKeyFor(String keyId) async => keys[keyId];
}

/// Publishes `PrescriptionUpdated` on demand, as F5 would.
final class _Announcer implements Feature {
  FeatureContext? context;
  final _Source source = _Source();
  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'announcer',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Announcer',
        description: 'Provides prescriptions and announces them.',
        extensionPoints: const {
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.eventPublish
        },
        publishes: const {EventType.prescriptionUpdated},
        subscribes: const <EventType>{},
        stages: const <StageId>{},
        capabilitiesProvided: const {Capability.prescription},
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
  void register(FeatureRegistry registry, FeatureContext context) {
    this.context = context;
    registry.provide(Capability.prescription, source);
  }

  void announce(String id) => context!.publish(
      PrescriptionUpdatedEvent(prescriptionId: id, source: 'clinician'));
  @override
  Future<void> dispose() async {}
}

void main() {
  late CoreDatabase db;
  late Kernel kernel;
  late _Announcer f;
  late PrescriptionIntake intake;
  late SimpleKeyPair clinician;
  late List<int> clinicianPub;
  late SpecSchemaValidator validator;
  const childId = 'c0ffee00-0000-4000-8000-000000000001';

  setUpAll(() async {
    final dir = Directory('${repoRoot().path}/Specs/schemas');
    validator = SpecSchemaValidator({
      for (final file in dir.listSync().whereType<File>())
        if (file.path.endsWith('.schema.json'))
          file.uri.pathSegments.last:
              readJson('Specs/schemas/${file.uri.pathSegments.last}'),
    });
    clinician = await Ed25519()
        .newKeyPairFromSeed(List<int>.generate(32, (i) => i + 1));
    clinicianPub = (await clinician.extractPublicKey()).bytes;
  });

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    final clock = FakeClock(wall: DateTime.utc(2027, 1, 12), mono: 0);
    final ledger =
        Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: 'ab');
    await ledger.open();
    ChildProfileStore(db).save(ChildProfile.fromJson(
        readJson('Specs/schemas/examples/valid/child_profile/basic.json')));
    kernel = Kernel(
        database: db, ledger: ledger, clock: clock, validator: validator);
    f = _Announcer();
    f.source.keys['clin_key_01'] = clinicianPub;
    intake = PrescriptionIntake(kernel, PrescriptionStore(db),
        childId: childId, validator: validator)
      ..attach();
    await kernel.loadFeatures([f]);
  });

  tearDown(() async {
    await kernel.shutdown();
    db.close();
  });

  Map<String, Object?> example() =>
      readJson('Specs/schemas/examples/valid/prescription/clinician_fixed.json')
        ..remove('signature');

  var n = 0;
  Future<IntakeResult> run(String tag, Map<String, Object?>? doc) async {
    // Ids must be UUIDs for the event schema; the tag keys the document.
    final id =
        '7a2d1d3e-0000-4000-8000-0000000${(++n).toString().padLeft(5, '0')}';
    if (doc != null) f.source.docs[id] = doc..['id'] = id;
    f.announce(id);
    await kernel.bus.drain();
    await intake.settle();
    return intake.results.last;
  }

  test('a verified clinician prescription is stored', () async {
    final signed = await signDocument(example(), clinician);
    f.source.docs[signed['id']! as String] = signed;
    f.announce(signed['id']! as String);
    await kernel.bus.drain();
    await intake.settle();
    final r = intake.results.last;
    expect(r.accepted, isTrue, reason: r.refusal?.name);
    final stored = PrescriptionStore(db).currentFor(childId, '2027-01-12')!;
    expect(stored.source, 'clinician');
    expect(stored.signature, signed['signature']);
    expect(stored.dailyMinutes, 60);
  });

  test('every other document is refused and nothing is stored', () async {
    final signed = await signDocument(example(), clinician);
    expect((await run('missing', null)).refusal, IntakeRefusal.noDocument);
    final tampered = Map<String, Object?>.of(signed)..['dailyMinutes'] = 180;
    expect((await run('t', tampered)).refusal, IntakeRefusal.badSignature);
    final otherKey = Map<String, Object?>.of(signed)
      ..['signedBy'] = 'clin_key_99';
    expect((await run('k', otherKey)).refusal, IntakeRefusal.unknownSigner);
    final local = Map<String, Object?>.of(signed)..['source'] = 'local';
    expect((await run('l', local)).refusal, IntakeRefusal.notClinicianSigned);
    final invalid = Map<String, Object?>.of(signed)..['dailyMinutes'] = 'sixty';
    expect((await run('i', invalid)).refusal, IntakeRefusal.invalidDocument);
    final otherChild = await signDocument(
        example()..['childId'] = 'c0ffee00-0000-4000-8000-000000000002',
        clinician);
    expect((await run('c', otherChild)).refusal, IntakeRefusal.wrongChild);
    expect(PrescriptionStore(db).currentFor(childId, '2027-01-12'), isNull);
    expect(intake.results.where((r) => r.accepted), isEmpty);
  });

  test('the Core default local provider is ignored by the intake', () async {
    // Local prescriptions are saved directly by the Core and announced with
    // source core; the intake must not try to verify them.
    final local = LocalPrescriptionProvider(
        PrescriptionStore(db), NamespacedStore(db, coreNamespace),
        childId: childId, today: () => '2027-01-12', sink: kernel);
    local.save(Prescription.fromJson(
        readJson('Specs/schemas/examples/valid/prescription/local_ramp.json')));
    await kernel.bus.drain();
    await intake.settle();
    expect(intake.results, isEmpty);
  });
}
