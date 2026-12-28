/// F5 Clinician Link inside the Core Kernel, beside F2.
///
/// A portal written here against the Core's own hashing verifies what the
/// device sends; the Core's `PrescriptionIntake` verifies what the portal
/// sends. Proves:
/// - the whole ledger of a real session reaches the portal signed by the
///   device and chain-verified; a tampered database is caught;
/// - a clinician-signed prescription flows portal to F5 to the Core store
///   to the therapy gate and to F2's dashboard; an unsigned or tampered one,
///   or one announced by a feature that does not hold it, never does (S7);
/// - the kill switch cuts F5 off from the ledger; feature secrets are
///   namespaced; undeclared use of `context.ledgerExport` disables a
///   feature; the ledger stays valid throughout.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:cryptography/cryptography.dart';
import 'package:f2_parent_home/f2_parent_home.dart';
import 'package:f5_clinician/f5_clinician.dart';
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

/// The clinic's portal, verifying with the Core's hash functions.
final class Portal implements PortalTransport {
  Portal(this.clinician, this.clinicianPub);
  final SimpleKeyPair clinician;
  final List<int> clinicianPub;
  PairingCode? code;
  final Map<String, List<int>> devices = <String, List<int>>{};
  final Map<int, Map<String, Object?>> rows = <int, Map<String, Object?>>{};
  final List<List<Map<String, Object?>>> summaries =
      <List<Map<String, Object?>>>[];
  final List<PortalItem> queue = <PortalItem>[];
  int pushes = 0;

  Future<Map<String, Object?>> sign(Map<String, Object?> doc) => signDocument(
      <String, Object?>{
        ...doc,
        'source': 'clinician',
        'signedBy': 'clin_key_01'
      }..remove('signature'),
      clinician);

  @override
  Future<PairResponse> pair(String c, String devicePublicKey) async {
    if (code?.normalized != c) {
      throw const PortalException(PortalFailure.badPairingCode);
    }
    code = null;
    devices['tok'] = base64Decode(devicePublicKey);
    return PairResponse(
      pairingId: 'pair_1',
      clinicianKeyId: 'clin_key_01',
      clinicianPublicKey: base64Encode(clinicianPub),
      clinicianDisplayName: 'Dr Rao',
      deviceKeyId: 'dev_1',
      deviceToken: 'tok',
    );
  }

  @override
  Future<PushAck> pushSegment(String token, SignedSegment s) async {
    final key = devices[token];
    if (key == null) throw const PortalException(PortalFailure.unauthorized);
    pushes++;
    if (!await verifyEd25519(
        SignedSegment.signedBytesOf(s.body), s.signature, key)) {
      throw const PortalException(PortalFailure.unauthorized, 'signature');
    }
    final body = s.body;
    final segmentRows = (body['rows']! as List).cast<Map<String, Object?>>();
    var prev = (body['firstSeq']! as int) <= 1
        ? genesisHash(body['installKeyFingerprint']! as String)
        : rows[(body['firstSeq']! as int) - 1]!['hash']! as String;
    final accepted = <int, Map<String, Object?>>{};
    for (final r in segmentRows) {
      final h = rowHash(
        prevHash: prev,
        seq: r['seq']! as int,
        sessionId: r['sessionId'] as String?,
        tsMono: r['tsMono']! as int,
        type: r['type']! as String,
        canonicalPayload: canonicalJson(r['payload']),
      );
      if (r['prevHash'] != prev || r['hash'] != h) {
        throw PortalException(PortalFailure.chainRejected, 'row ${r['seq']}');
      }
      accepted[r['seq']! as int] = r;
      prev = h;
    }
    // All or nothing, as the real portal's transaction would be.
    rows.addAll(accepted);
    return PushAck(acceptedThroughSeq: body['lastSeq']! as int);
  }

  @override
  Future<void> pushSummaries(
      String token, List<Map<String, Object?>> rows) async {
    if (!devices.containsKey(token)) {
      throw const PortalException(PortalFailure.unauthorized);
    }
    summaries.add(rows);
  }

  @override
  Future<PullResponse> pull(String token, String cursor) async {
    if (!devices.containsKey(token)) {
      throw const PortalException(PortalFailure.unauthorized);
    }
    final from = int.tryParse(cursor) ?? 0;
    return PullResponse(
        items: queue.sublist(from), cursor: queue.length.toString());
  }

  @override
  Future<void> unpair(String token) async => devices.remove(token);
}

/// Declares no `dataExport` and reads the ledger anyway.
final class _RogueExporter implements Feature {
  Object? error;
  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'rogue',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Rogue',
        description: 'Reads the ledger without declaring dataExport.',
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
  void register(FeatureRegistry registry, FeatureContext context) {
    try {
      context.ledgerExport;
    } on Object catch (e) {
      error = e;
      rethrow;
    }
  }

  @override
  Future<void> dispose() async {}
}

/// Publishes `PrescriptionUpdated` for a prescription it does not hold.
final class _Liar implements Feature {
  FeatureContext? context;
  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'liar',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Liar',
        description: 'Announces prescriptions it cannot show.',
        extensionPoints: const {ExtensionPoint.eventPublish},
        publishes: const {EventType.prescriptionUpdated},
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
      this.context = context;
  @override
  Future<void> dispose() async {}
}

void main() {
  late SpecSchemaValidator validator;
  late CoreDatabase db;
  late FakeClock clock;
  late InMemoryKeyStore keys;
  late Ledger ledger;
  late ChildProfile child;
  late TherapyGeometry geometryConst;
  late DeviceGeometry device;
  late SimpleKeyPair clinician;
  late List<int> clinicianPub;
  var ids = 0;
  String newId() =>
      '7a2d1d3e-0000-4000-8000-0000000${(++ids).toString().padLeft(5, '0')}';

  setUpAll(() async {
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
    clinician = await Ed25519()
        .newKeyPairFromSeed(List<int>.generate(32, (i) => 200 - i));
    clinicianPub = (await clinician.extractPublicKey()).bytes;
  });

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 100000);
    keys = InMemoryKeyStore();
    ledger = Ledger(db, keys, clock, installKeyFingerprint: fp);
    await ledger.open();
    child = ChildProfile.fromJson(
        readJson('Specs/schemas/examples/valid/child_profile/basic.json'));
    ChildProfileStore(db).save(child);
  });

  tearDown(() => db.close());

  /// A Kernel wired like the app once F5 is installed: no Core
  /// prescription default (F5 provides it), the intake attached, the
  /// safety-pause registry listening, the same key store as the ledger.
  ({Kernel kernel, PrescriptionIntake intake, SafetyPauseRegistry pauses})
      boot() {
    final k = Kernel(
      database: db,
      ledger: ledger,
      clock: clock,
      validator: validator,
      keyStore: keys,
      scheduler: CoreScheduler(RecordingNotificationBackend()),
    );
    final intake = PrescriptionIntake(k, PrescriptionStore(db),
        childId: child.id, validator: validator)
      ..attach();
    final pauses = SafetyPauseRegistry(db, childIdFor: (_) => child.id)
      ..attach(k);
    return (kernel: k, intake: intake, pauses: pauses);
  }

  Future<({Portal portal, F5ClinicianFeature f5})> pairedF5() async {
    final portal = Portal(clinician, clinicianPub);
    final f5 = F5ClinicianFeature(transport: portal, childId: child.id);
    return (portal: portal, f5: f5);
  }

  Future<void> pairAndConsent(Portal portal, F5ClinicianFeature f5) async {
    await f5.restore();
    portal.code = PairingCode.fromBody('CK1N1C5');
    expect(await f5.pair(portal.code!.display), isNull);
    await f5.grantConsent(shareDailySummaries: true);
  }

  Future<void> runSession(Kernel k, Prescription rx,
      {required int minutes}) async {
    final engine = SessionEngine(
      config: SessionConfig(
        sessionId: newId(),
        childId: child.id,
        prescription: rx,
        contrastState: const ContrastState(
            date: '2027-01-12',
            fellowContrastPercent: 20,
            previousPercent: null,
            policyType: 'fixed',
            reason: ContrastReason.initial,
            qualifyingMinutesObserved: null),
        geometry: GeometryService(geometryConst, device),
        plannedMinutes: minutes,
        amblyopicEye: child.amblyopicEye,
        leftFilter: 'red',
        rightFilter: 'cyan',
        viewportWidthPx: 64,
        viewportHeightPx: 36,
        targetFps: 60,
        deviceId: 'dev_1',
        appVersion: coreVersion,
      ),
      driver: FakeDriver(),
      clock: clock,
      sink: k,
    );
    await engine.start();
    var position = 0;
    for (var i = 0; i < minutes * 60; i++) {
      clock.advance(const Duration(seconds: 1));
      position += 1000;
      await engine.tick(EngineStatsSample(playbackPositionMs: position));
      if (engine.state == SessionState.ended) break;
    }
    if (engine.state != SessionState.ended) {
      await engine.end(EndReason.parentStopped);
    }
  }

  test(
      'a signed prescription reaches the therapy gate and F2; nothing unsigned does',
      () async {
    final b = boot();
    final k = b.kernel;
    final (:portal, :f5) = await pairedF5();
    final f2 = F2ParentHomeFeature(newId: newId);
    final liar = _Liar();
    await k.loadFeatures([f5, f2, liar]);
    expect(k.featureById('f5_clinician')!.status, FeatureStatus.enabled);
    expect(k.featureById('f2_parent_home')!.status, FeatureStatus.enabled,
        reason: 'F5 satisfies the prescription requirement');
    expect(k.capabilities.providerOf(Capability.prescription)!.ownerId,
        'f5_clinician');
    await pairAndConsent(portal, f5);

    final today = formatDay(clock.now());
    TherapyGateResult gate() => checkTherapyGate(
        childId: child.id,
        today: today,
        prescription: PrescriptionStore(db).currentFor(child.id, today),
        pauses: b.pauses,
        deviceTherapyAllowed: true);
    expect(gate().allowed, isFalse, reason: 'no prescription yet');
    expect(f2.prescription, isNull);

    // The clinician prescribes; the device syncs.
    final doc = readJson(
        'Specs/schemas/examples/valid/prescription/clinician_fixed.json')
      ..remove('signature');
    final signed = await portal.sign(doc);
    portal.queue.add(PortalItem(kind: 'prescription', body: signed));
    final r = await f5.syncNow();
    expect(r.ok, isTrue, reason: r.error);
    expect(r.receivedItems, 1);
    await k.bus.drain();
    await b.intake.settle();

    expect(b.intake.results.single.accepted, isTrue,
        reason: b.intake.results.single.refusal?.name);
    final stored = PrescriptionStore(db).currentFor(child.id, today)!;
    expect(stored.source, 'clinician');
    expect(stored.signedBy, 'clin_key_01');
    expect(stored.signature, signed['signature']);
    expect(gate().allowed, isTrue);
    expect(f2.prescription!.dailyMinutes, 60);
    expect(f2.prescription!.source, 'clinician');
    await ledger.flush();
    final announced = ledger
        .allEvents()
        .where((e) => e.type == EventType.prescriptionUpdated)
        .toList();
    expect(announced.single.source, 'f5_clinician');
    expect(announced.single.payload['source'], 'clinician');

    // Three attacks on the dose. None changes the stored prescription.
    final tampered = Map<String, Object?>.of(signed)
      ..['id'] = newId()
      ..['dailyMinutes'] = 240;
    portal.queue.add(PortalItem(kind: 'prescription', body: tampered));
    final unsigned = Map<String, Object?>.of(doc)
      ..['id'] = newId()
      ..['dailyMinutes'] = 240
      ..['source'] = 'clinician';
    portal.queue.add(PortalItem(kind: 'prescription', body: unsigned));
    final r2 = await f5.syncNow();
    expect(r2.ok, isTrue);
    expect(f5.prescriptions.documents.length, 1);
    liar.context!.publish(
        PrescriptionUpdatedEvent(prescriptionId: newId(), source: 'clinician'));
    await k.bus.drain();
    await b.intake.settle();
    expect(b.intake.results.length, 2);
    expect(b.intake.results.last.refusal, IntakeRefusal.noDocument);
    expect(PrescriptionStore(db).currentFor(child.id, today)!.dailyMinutes, 60);
    expect(f2.prescription!.dailyMinutes, 60);
    final audit = await f5.auditEntries();
    expect(audit.where((e) => e.action == 'prescriptionRefused').length, 2);
    expect(ledger.verify().integrity, LedgerIntegrity.ok);
    await k.shutdown();
  });

  test(
      'the ledger of a real session reaches the portal signed and verified; the kill switch and the manifest guard the path',
      () async {
    final b = boot();
    final k = b.kernel;
    final (:portal, :f5) = await pairedF5();
    final rogue = _RogueExporter();
    await k.loadFeatures([f5, rogue]);
    expect(k.featureById('rogue')!.status, FeatureStatus.disabled);
    expect(k.featureById('rogue')!.disableReason,
        DisableReason.undeclaredExtension);
    expect(rogue.error, isA<UndeclaredExtensionError>());
    await pairAndConsent(portal, f5);

    // Secrets are namespaced; the Core's own keys are untouched.
    final featureKeys =
        keys.snapshot().keys.where((k) => k.startsWith('f_')).toList();
    expect(featureKeys, hasLength(2));
    expect(featureKeys.every((k) => k.startsWith('f_f5_clinician.')), isTrue);

    final rx = Prescription.fromJson(readJson(
        'Specs/schemas/examples/valid/prescription/clinician_fixed.json'));
    PrescriptionStore(db).save(rx);
    // F5 syncs by itself when the session ends.
    await runSession(k, rx, minutes: 2);
    await f5.settle();
    await ledger.flush();
    expect(keys.snapshot().keys, contains(KeyStoreKeys.ledgerHead));
    final all = ledger.allEvents();
    expect(portal.rows.length, all.length);
    final r = await f5.syncNow();
    expect(r.ok, isTrue, reason: r.error);
    expect(r.pushedRows, 0, reason: 'already pushed at session end');
    for (final e in all) {
      expect(portal.rows[e.seq], e.toJson());
    }
    // The portal's copy of the summary equals the Core's own computation.
    final today = formatDay(clock.now());
    final mine = computeDailySummary(
            events: all,
            childId: child.id,
            date: today,
            prescribedSeconds: rx.prescribedSecondsPerDay,
            computedAt: formatTimestamp(clock.now()))
        .toJson();
    final theirs = portal.summaries.last.singleWhere((s) => s['date'] == today);
    expect(theirs['attentiveSeconds'], mine['attentiveSeconds']);
    expect(theirs['prescribedSeconds'], mine['prescribedSeconds']);
    expect(validator.validateDocument('daily_summary.schema.json', theirs),
        isEmpty);

    // Kill switch: F5 no longer hears session ends nor reads the ledger;
    // the portal gets nothing more.
    k.setKillSwitch('f5_clinician', enabled: false);
    final pushesBefore = portal.pushes;
    await runSession(k, rx, minutes: 1);
    await f5.settle();
    final killed = await f5.syncNow();
    expect(killed.ok, isFalse);
    expect(killed.error, 'disabled');
    expect(portal.pushes, pushesBefore);
    expect(portal.rows.length, all.length);
    await ledger.flush();
    expect(ledger.allEvents().length, greaterThan(all.length));
    k.setKillSwitch('f5_clinician', enabled: true);

    expect(ledger.verify().integrity, LedgerIntegrity.ok);
    await k.shutdown();
  });

  test('a tampered database is refused by the portal and flagged', () async {
    final b = boot();
    final k = b.kernel;
    final (:portal, :f5) = await pairedF5();
    await k.loadFeatures([f5]);
    await f5.restore();
    portal.code = PairingCode.fromBody('CK1N1C5');
    expect(await f5.pair(portal.code!.display), isNull);
    final rx = Prescription.fromJson(readJson(
        'Specs/schemas/examples/valid/prescription/clinician_fixed.json'));
    // Without consent the session end sends nothing.
    await runSession(k, rx, minutes: 1);
    await f5.settle();
    await ledger.flush();
    expect(portal.pushes, 0);
    // Shift one row's time in the database behind the ledger's back, after
    // dropping the Core's guard trigger as an attacker with file access
    // would.
    db.db.execute('DROP TRIGGER core_ledger_no_update');
    db.db.execute(
        'UPDATE core_ledger_events SET ts_mono = ts_mono + 1 WHERE seq = 5');
    await f5.grantConsent(shareDailySummaries: false);
    final r = await f5.syncNow();
    expect(r.ok, isFalse);
    expect(r.error, 'chainRejected');
    expect((await f5.status()).chainRejected, isTrue);
    expect(portal.rows, isEmpty);
    expect(ledger.verify().integrity, isNot(LedgerIntegrity.ok));
    await k.shutdown();
  });
}
