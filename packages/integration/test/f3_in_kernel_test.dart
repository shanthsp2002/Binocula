/// F3 Fun inside the real Kernel, beside F2, with real sessions.
///
/// Sessions run through the Core's `SessionEngine` into the Kernel with F2
/// and F3 both loaded. F3's companion cues follow the attentive seconds the
/// engine ledgers; a completed block earns a sticker; once the day's
/// prescription is met no more are granted; a short stopped session earns
/// the one showed-up sticker; the book survives a second launch; and F2's
/// figures are unchanged by F3's presence (features cannot see each other).
/// The kill switch for F3 leaves therapy and F2 untouched.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f2_parent_home/f2_parent_home.dart';
import 'package:f3_fun/f3_fun.dart';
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

void main() {
  late SpecSchemaValidator validator;
  late CoreDatabase db;
  late FakeClock clock;
  late Ledger ledger;
  late ChildProfile child;
  late Prescription rx;
  late TherapyGeometry geometryConst;
  late DeviceGeometry device;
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
    // 3 minutes a day keeps the test short: two 2-minute blocks cross it.
    rx = Prescription.fromJson({
      ...readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'),
      'dailyMinutes': 3
    });
  });

  tearDown(() => db.close());

  ({Kernel kernel, LocalPrescriptionProvider rxProvider}) boot() {
    final provider = LocalPrescriptionProvider(
        PrescriptionStore(db), NamespacedStore(db, coreNamespace),
        childId: child.id, today: () => formatDay(clock.now()));
    final k = Kernel(
        database: db,
        ledger: ledger,
        clock: clock,
        validator: validator,
        coreDefaults: <Capability, Object>{Capability.prescription: provider});
    provider.sink = k;
    SafetyPauseRegistry(db, childIdFor: (_) => child.id).attach(k);
    return (kernel: k, rxProvider: provider);
  }

  /// Runs one session of [minutes]; stops early after [stopAfterSeconds]
  /// when given. The first [inattentiveTicks] ticks are inattentive.
  Future<String> runSession(Kernel k,
      {required int minutes,
      int inattentiveTicks = 0,
      int? stopAfterSeconds}) async {
    final sessionId = newId();
    final engine = SessionEngine(
      config: SessionConfig(
        sessionId: sessionId,
        childId: child.id,
        prescription: rx,
        contrastState: const ContrastState(
            date: '2027-01-12',
            fellowContrastPercent: 20,
            previousPercent: null,
            policyType: 'ramp',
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
    final total = stopAfterSeconds ?? minutes * 60;
    var position = 0;
    for (var i = 0; i < total; i++) {
      if (i < inattentiveTicks) {
        engine.attentionSample(facePresent: false, confidence: 1.0);
      }
      clock.advance(const Duration(seconds: 1));
      position += 1000;
      await engine.tick(EngineStatsSample(playbackPositionMs: position));
      if (engine.state == SessionState.ended) break;
    }
    if (engine.state != SessionState.ended) {
      await engine.end(EndReason.childStopped);
    }
    await k.bus.drain();
    return sessionId;
  }

  test(
      'cues follow the ledgered dose; stickers stop at the prescription; F2 is unaffected',
      () async {
    final b = boot();
    final k = b.kernel;
    final f2 = F2ParentHomeFeature(newId: newId);
    final f3 = F3FunFeature(reducedMotion: () => true);
    await k.loadFeatures([f2, f3]);
    expect(k.featureById('f3_fun')!.status, FeatureStatus.enabled);
    b.rxProvider.save(rx);
    final cues = <CompanionCue>[];
    final grants = <StickerGrant>[];
    f3.cues.listen(cues.add);
    f3.grants.listen(grants.add);

    // Block 1: 2 minutes, 30 inattentive seconds. Block 2: 2 minutes,
    // crosses the 3-minute target. Block 3: nothing more today.
    final s1 = await runSession(k, minutes: 2, inattentiveTicks: 30);
    final s2 = await runSession(k, minutes: 2);
    final s3 = await runSession(k, minutes: 2);
    await f3.settle();
    await Future<void>.delayed(Duration.zero);
    await ledger.flush();

    expect(cues.where((c) => c.kind == CueKind.greet).length, 3);
    expect(cues.where((c) => c.kind == CueKind.finished).length, 3,
        reason:
            'the companion celebrates finishing whatever the sticker rules say');
    final firstBlock =
        cues.takeWhile((c) => c.kind != CueKind.finished).toList();
    // Block 1 is 120 s: the quarter (30 attentive seconds) falls inside the
    // 60-second gap after the greeting and is skipped; half fires at 60.
    expect(firstBlock.map((c) => c.kind), [CueKind.greet, CueKind.half]);
    expect(firstBlock[1].attentiveSeconds, 60,
        reason: 'half of 120 s, counted in attentive seconds');
    expect(cues.every((c) => c.reducedMotion), isTrue);

    expect(grants.map((g) => g.sessionId), [s1, s2]);
    expect(grants.map((g) => g.reason).toSet(), {GrantReason.finished});
    expect(await f3.grantFor(child.id, s3), isNull);
    expect(f3.lastRefusal, NoGrantReason.prescriptionMet);
    final summary = await f3.book.summary(child.id, formatDay(clock.now()));
    expect(summary.total, 2);
    expect(summary.runDays, 1);

    // The attentive seconds F3 counted equal the ledger's.
    final events = ledger.allEvents();
    final core = computeDailySummary(
        events: events,
        childId: child.id,
        date: '2027-01-12',
        prescribedSeconds: rx.prescribedSecondsPerDay,
        computedAt: formatTimestamp(clock.now()));
    expect(core.attentiveSeconds, 120 - 30 + 120 + 120);
    expect((await f2.adherence.totalsFor('2027-01-12')).attentiveSeconds,
        core.attentiveSeconds);
    expect((await f2.adherence.totalsFor('2027-01-12')).blocks, 3);
    expect(
        events.where((e) => e.source != 'core').map((e) => e.type).toSet(),
        {EventType.prescriptionUpdated}
            .difference({EventType.prescriptionUpdated}),
        reason: 'F3 publishes nothing');
    expect(ledger.verify().integrity, LedgerIntegrity.ok);

    // Second launch: the book is still there.
    await k.shutdown();
    final b2 = boot();
    final again = F3FunFeature();
    await b2.kernel.loadFeatures([again]);
    expect((await again.book.grants(child.id)).length, 2);
    expect(db.versionOf('f_f3_fun'), f3SchemaVersion);
    await b2.kernel.shutdown();
  });

  test(
      'a short stopped session earns the showed-up sticker once; killing F3 changes nothing else',
      () async {
    final b = boot();
    final k = b.kernel;
    final f2 = F2ParentHomeFeature(newId: newId);
    final f3 = F3FunFeature();
    await k.loadFeatures([f2, f3]);
    // A full hour a day, so the cap plays no part here.
    rx = Prescription.fromJson({...rx.toJson(), 'dailyMinutes': 60});
    b.rxProvider.save(rx);
    final grants = <StickerGrant>[];
    f3.grants.listen(grants.add);
    await runSession(k, minutes: 20, stopAfterSeconds: showedUpSeconds + 5);
    await runSession(k, minutes: 20, stopAfterSeconds: showedUpSeconds + 5);
    await f3.settle();
    await Future<void>.delayed(Duration.zero);
    expect(grants.map((g) => g.reason), [GrantReason.showedUp]);
    expect(f3.lastRefusal, NoGrantReason.showedUpToday);

    k.setKillSwitch('f3_fun', enabled: false);
    expect(k.featureById('f3_fun')!.status, FeatureStatus.disabled);
    await runSession(k, minutes: 1);
    await ledger.flush();
    expect(grants.length, 1);
    expect((await f2.adherence.totalsFor('2027-01-12')).blocks, 3);
    expect(ledger.verify().integrity, LedgerIntegrity.ok);
    await k.shutdown();
  });
}
