/// F2 Parent Home inside the real Kernel, with real sessions.
///
/// The gate for F2 asks that every dashboard figure be reproduced from
/// ledger events by an independent test. Here sessions run through the
/// Core's `SessionEngine` into the Kernel over three days; F2 builds its
/// figures from the `SessionEnded` events it is delivered, and this test
/// recomputes each day from the raw ledger with the Core's
/// `computeDailySummary`, a different code path over different rows
/// (`SessionTick` and `SessionResumed`, not `SessionEnded`). The two must
/// agree. Also: a symptom report raises a pause that the Core's
/// `SafetyPauseRegistry` records and the `TherapyGate` honours until the
/// parent clears it; the feature reads the prescription summary from the
/// Core's default provider; and reminders land in the Core scheduler within
/// its quiet hours.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f2_parent_home/f2_parent_home.dart';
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
  late RecordingNotificationBackend notifications;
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
    notifications = RecordingNotificationBackend();
  });

  tearDown(() => db.close());

  /// A Kernel wired like the app: the Core prescription provider as the
  /// `prescription` default, the safety-pause registry listening, and the
  /// scheduler over a recording backend.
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
      scheduler: CoreScheduler(notifications),
      coreDefaults: <Capability, Object>{Capability.prescription: provider},
    );
    provider.sink = k;
    final pauses = SafetyPauseRegistry(db, childIdFor: (_) => child.id)
      ..attach(k);
    return (kernel: k, rxProvider: provider, pauses: pauses);
  }

  /// Runs one session of [minutes] playback with [inattentiveTicks] ticks
  /// marked inattentive and one pause of [pauseSeconds].
  Future<void> runSession(Kernel k,
      {required int minutes,
      int inattentiveTicks = 0,
      int pauseSeconds = 0}) async {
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
    final totalTicks = minutes * 60;
    var position = 0;
    for (var i = 0; i < totalTicks; i++) {
      if (pauseSeconds > 0 && i == totalTicks ~/ 2) {
        await engine.pause(PauseCause.parent);
        clock.advance(Duration(seconds: pauseSeconds));
        await engine.resume();
      }
      if (i < inattentiveTicks) {
        engine.attentionSample(facePresent: false, confidence: 1.0);
      }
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
      'dashboard figures match the Core daily summary recomputed from the ledger',
      () async {
    final b = boot();
    final k = b.kernel;
    final f2 = F2ParentHomeFeature(newId: newId);
    await k.loadFeatures([f2]);
    expect(k.featureById('f2_parent_home')!.status, FeatureStatus.enabled);
    b.rxProvider.save(rx);
    expect(f2.prescription!.dailyMinutes, rx.dailyMinutes);

    // Day 1 (12 Jan): two sessions, one with inattention; day 2: one with a
    // pause; day 3: nothing; day 4 (15 Jan): one short session.
    await runSession(k, minutes: 2, inattentiveTicks: 20);
    await runSession(k, minutes: 1);
    clock.advance(const Duration(hours: 20));
    await runSession(k, minutes: 2, pauseSeconds: 30);
    clock.advance(const Duration(days: 2));
    await runSession(k, minutes: 1);
    await k.bus.drain();
    await ledger.flush();
    expect(ledger.verify().integrity, LedgerIntegrity.ok);

    final events = ledger.allEvents();
    for (final day in [
      '2027-01-12',
      '2027-01-13',
      '2027-01-14',
      '2027-01-15'
    ]) {
      final core = computeDailySummary(
          events: events,
          childId: child.id,
          date: day,
          prescribedSeconds: rx.prescribedSecondsPerDay,
          computedAt: formatTimestamp(clock.now()));
      final mine = await f2.adherence.totalsFor(day);
      expect(mine.attentiveSeconds, core.attentiveSeconds,
          reason: '$day attentive');
      expect(mine.elapsedSeconds, core.elapsedSeconds, reason: '$day elapsed');
      expect(mine.pausedSeconds, core.pausedSeconds, reason: '$day paused');
      expect(mine.blocks, core.blocks, reason: '$day blocks');
    }
    expect((await f2.adherence.totalsFor('2027-01-12')).attentiveSeconds,
        3 * 60 - 20);
    expect((await f2.adherence.totalsFor('2027-01-13')).pausedSeconds, 30);
    expect((await f2.adherence.totalsFor('2027-01-14')).blocks, 0);

    final snap = await f2.dashboard('2027-01-15');
    expect(snap.todayMinutes, 1);
    // Day 1 had 2:40 attentive (20 inattentive seconds), so 2 whole minutes.
    expect(snap.weekMinutes, 2 + 2 + 1);
    expect(snap.weeklyTargetMinutes, rx.dailyMinutes * rx.daysPerWeek);
    expect(snap.nextFollowUp, rx.followUps.first);
    expect(snap.prescriptionSource, 'local');
    expect(snap.openPauseCount, 0);

    // A second launch over the same database keeps the figures.
    await k.shutdown();
    final b2 = boot();
    final again = F2ParentHomeFeature(newId: newId);
    await b2.kernel.loadFeatures([again]);
    expect((await again.adherence.totalsFor('2027-01-12')).attentiveSeconds,
        3 * 60 - 20);
    expect(db.versionOf('f_f2_parent_home'), f2SchemaVersion);
    await b2.kernel.shutdown();
  });

  test('a symptom report pauses therapy in the Core until the parent clears it',
      () async {
    final b = boot();
    final k = b.kernel;
    final f2 = F2ParentHomeFeature(newId: newId);
    await k.loadFeatures([f2]);
    b.rxProvider.save(rx);
    TherapyGateResult gate() => checkTherapyGate(
        childId: child.id,
        today: formatDay(clock.now()),
        prescription: b.rxProvider.currentPrescription,
        pauses: b.pauses,
        deviceTherapyAllowed: true);
    expect(gate().allowed, isTrue);

    final pauseId = (await f2.reportSymptom(
        kind: 'doubleVision',
        severity: 'moderate',
        duringSession: false,
        note: 'at dinner'))!;
    await k.bus.drain();
    await ledger.flush();
    expect(gate().allowed, isFalse);
    expect(gate().blocks, [TherapyBlock.safetyPauseOpen]);
    final corePause = b.pauses.open(child.id).single;
    expect(corePause.id, pauseId);
    expect(corePause.reason, 'doubleVision');
    expect(corePause.raisedBy, 'parent');
    expect(
        validator.validateDocument(
            'safety_pause.schema.json', corePause.toJson()),
        isEmpty);
    expect((await f2.dashboard(formatDay(clock.now()))).openPauseCount, 1);

    final rows = ledger.allEvents();
    expect(
        rows.map((e) => e.type),
        containsAll([
          EventType.prescriptionUpdated,
          EventType.adverseEventReported,
          EventType.safetyPauseRaised
        ]));
    expect(rows.where((e) => e.source == 'f2_parent_home').length, 2);

    clock.advance(const Duration(hours: 12));
    expect(await f2.clearPause(pauseId, note: 'fine this morning'), isTrue);
    await k.bus.drain();
    await ledger.flush();
    expect(gate().allowed, isTrue);
    expect(b.pauses.byId(pauseId)!.clearedBy, 'parent');
    expect(b.pauses.byId(pauseId)!.clearedAt, formatTimestamp(clock.now()));
    expect((await f2.pauses.open()), isEmpty);
    expect(ledger.verify().integrity, LedgerIntegrity.ok);
    for (final r in ledger.allEvents()) {
      expect(validator.validateDocument('ledger_event.schema.json', r.toJson()),
          isEmpty);
    }
    await k.shutdown();
  });

  test('reminders go through the Core scheduler and quiet hours apply',
      () async {
    final b = boot();
    final k = b.kernel;
    final f2 = F2ParentHomeFeature(newId: newId);
    await k.loadFeatures([f2]);
    final late = await f2.reminders
        .apply(const ReminderSettings(enabled: true, hour: 21, minute: 30));
    expect(late.refusal, ScheduleRefusal.quietHours);
    expect(notifications.scheduled, isEmpty);
    final ok = await f2.reminders
        .apply(const ReminderSettings(enabled: true, hour: 17, minute: 0));
    expect(ok.accepted, isTrue);
    expect(notifications.scheduled.keys, ['f2_parent_home:daily']);
    expect(k.scheduler.remindersOf('f2_parent_home').keys, ['daily']);
    // Disabling the feature cancels its reminders.
    k.setKillSwitch('f2_parent_home', enabled: false);
    await Future<void>.delayed(Duration.zero);
    expect(notifications.scheduled, isEmpty);
    await k.shutdown();
  });

  test('a feature using the scheduler without declaring it is disabled',
      () async {
    final b = boot();
    final k = b.kernel;
    final rogue = _RogueFeature();
    await k.loadFeatures([rogue]);
    expect(k.featureById('rogue')!.status, FeatureStatus.disabled);
    expect(k.featureById('rogue')!.disableReason,
        DisableReason.undeclaredExtension);
    await k.shutdown();
  });
}

/// Declares nothing and reaches for the scheduler anyway.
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
      context.scheduler;
  @override
  Future<void> dispose() async {}
}
