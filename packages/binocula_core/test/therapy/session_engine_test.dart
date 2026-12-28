/// Session engine behaviour: the full lifecycle with a fake driver and a fake
/// clock, dose counting with and without attention, mask rotation and
/// cross-fade, pauses and interruptions, the 10-minute resume window, the
/// distance watchdog, and schema validity of every ledger row, the session
/// row and every engine parameter set.
library;

import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';
const String sid = '7a2d1d3e-0000-4000-8000-00000000abcd';
const String child = 'c0ffee00-0000-4000-8000-000000000001';

/// Records every call so tests can assert on what the engine was told.
final class FakeDriver implements RenderDriver {
  int nextTexture = 1;
  final List<Map<String, Object?>> params = <Map<String, Object?>>[];
  final List<int> uploads = <int>[];
  int plays = 0, pauses = 0;

  @override
  Future<int> uploadMask(Uint8List rg8,
      {required int widthPx, required int heightPx}) async {
    expect(rg8.length, widthPx * heightPx * 2);
    uploads.add(nextTexture);
    return nextTexture++;
  }

  @override
  void setParams(Map<String, Object?> paramsJson) {
    expect(
        SpecSchemas.instance.validate('engine_params.schema.json', paramsJson),
        isEmpty);
    params.add(paramsJson);
  }

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> pause() async => pauses++;
}

void main() {
  final geometryConst =
      TherapyGeometry.fromJson(readJson('Specs/devices/therapy_geometry.json'));
  final profiles =
      DisplayProfiles.fromJson(readJson('Specs/devices/display_profiles.json'));
  final prescription = Prescription.fromJson(
      readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));

  late CoreDatabase db;
  late Ledger ledger;
  late FakeClock clock;
  late FakeDriver driver;
  late GeometryService geometry;

  SessionEngine engine(
      {int plannedMinutes = 1,
      MaskPolicy? maskPolicy,
      String displayMode = 'anaglyph',
      EncoderParams? encoder}) {
    final rx = maskPolicy == null
        ? prescription
        : Prescription.fromJson(
            {...prescription.toJson(), 'maskPolicy': maskPolicy.toJson()});
    return SessionEngine(
      config: SessionConfig(
        sessionId: sid,
        childId: child,
        prescription: rx,
        contrastState: const ContrastState(
            date: '2027-01-12',
            fellowContrastPercent: 20,
            previousPercent: null,
            policyType: 'ramp',
            reason: ContrastReason.initial,
            qualifyingMinutesObserved: null),
        geometry: geometry,
        plannedMinutes: plannedMinutes,
        amblyopicEye: 'left',
        leftFilter: 'red',
        rightFilter: 'cyan',
        viewportWidthPx: 160,
        viewportHeightPx: 90,
        targetFps: 60,
        deviceId: 'dev_1',
        appVersion: coreVersion,
        contentId: 'local:abc',
        brightnessFraction: 0.24,
        maskSeed: 1001,
        displayMode: displayMode,
        encoder: encoder,
      ),
      driver: driver,
      clock: clock,
      sink: ledger,
    );
  }

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 100000);
    ledger = Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
    await ledger.open();
    driver = FakeDriver();
    final device = DeviceGeometry.fromProfile(profiles.byId('iphone_12')!,
        deviceId: 'dev_1',
        geometryVersion: geometryConst.version,
        updatedAt: '2027-01-12T16:00:00.000Z');
    geometry = GeometryService(geometryConst, device);
  });

  tearDown(() => db.close());

  Future<void> runSeconds(SessionEngine e, int seconds) async {
    for (var i = 0; i < seconds; i++) {
      clock.advance(const Duration(seconds: 1));
      await e.tick(EngineStatsSample(
          playbackPositionMs: e.elapsedSeconds * 1000,
          frameTimeP95Ms: 8.5,
          droppedFrames: 0));
    }
  }

  test(
      'a feature display mode needs its encoder; with one it reaches the driver',
      () async {
    expect(() => engine(displayMode: 'splitStereo').start(), throwsStateError);
    final e = engine(
        displayMode: 'splitStereo',
        encoder:
            const SplitStereoParams(ipdPx: 1100, lensDistortion: [0.34, 0.55]));
    await e.start();
    final enc = (driver.params.last['encoder']! as Map).cast<String, Object?>();
    expect(enc['type'], 'splitStereo');
    expect(enc['ipdPx'], 1100);
    expect(
        SpecSchemas.instance
            .validate('engine_params.schema.json', driver.params.last),
        isEmpty);
    await e.end(EndReason.parentStopped);
    await ledger.flush();
    final started = ledger
        .allEvents()
        .where((r) => r.type == EventType.sessionStarted)
        .single;
    expect(started.payload['displayMode'], 'splitStereo');
  });

  test('a full block: start, ticks, completion, and every row validates',
      () async {
    final e = engine(plannedMinutes: 1);
    expect(e.state, SessionState.preparing);
    await e.start();
    expect(e.state, SessionState.playing);
    expect(driver.plays, 1);
    expect(driver.uploads, [1]);
    await runSeconds(e, 59);
    expect(e.state, SessionState.playing);
    expect(e.progress, closeTo(59 / 60, 1e-9));
    await runSeconds(e, 1);
    expect(e.state, SessionState.ended);
    expect(e.endReason, EndReason.completed);
    expect(e.elapsedSeconds, 60);
    expect(e.attentiveSeconds, 60,
        reason: 'no attention source: every tick counts');
    await ledger.flush();
    final rows = ledger.allEvents();
    expect(rows.first.type, EventType.sessionStarted);
    expect(rows.last.type, EventType.sessionEnded);
    expect(rows.where((r) => r.type == EventType.sessionTick).length, 60);
    // A rotation happened at 30 s with a 0.5 s cross-fade.
    expect(rows.where((r) => r.type == EventType.maskRotated).length, 1);
    for (final r in rows) {
      expect(
          SpecSchemas.instance.validate('ledger_event.schema.json', r.toJson()),
          isEmpty,
          reason: 'row ${r.seq}');
    }
    expect(
        SpecSchemas.instance.validate('session.schema.json', e.sessionJson()),
        isEmpty);
    expect(e.sessionJson()['endReason'], 'completed');
    expect(driver.params.isNotEmpty, isTrue);
    final encoder = driver.params.first['encoder']! as Map<String, Object?>;
    expect(encoder['amblyopicChannel'], 'red');
    expect(driver.params.first['fellowContrast'], 0.2);
    // Daily summary agrees with the engine's own totals.
    final summary = computeDailySummary(
        events: rows,
        childId: child,
        date: '2027-01-12',
        prescribedSeconds: 3600,
        computedAt: formatTimestamp(clock.now()));
    expect(summary.attentiveSeconds, 60);
    expect(summary.elapsedSeconds, 60);
    expect(summary.blocks, 1);
  });

  test('attention samples fold into ticks and dose', () async {
    final e = engine(plannedMinutes: 5);
    await e.start();
    // Second 1: face present, gaze on screen.
    e.attentionSample(
        facePresent: true, gazeOnScreen: true, distanceCm: 35, confidence: 0.9);
    await runSeconds(e, 1);
    // Second 2: no face.
    e.attentionSample(facePresent: false, confidence: 0.9);
    await runSeconds(e, 1);
    // Second 3: no samples at all.
    await runSeconds(e, 1);
    // Second 4: face but gaze off screen.
    e.attentionSample(facePresent: true, gazeOnScreen: false);
    await runSeconds(e, 1);
    expect(e.elapsedSeconds, 4);
    expect(e.attentiveSeconds, 2);
    await ledger.flush();
    final ticks = ledger
        .allEvents()
        .where((r) => r.type == EventType.sessionTick)
        .map((r) => r.payload)
        .toList();
    expect(ticks.map((t) => t['attentive']), [true, false, null, false]);
    expect(ticks[0]['distanceInRange'], isTrue);
    expect(ticks[0]['distanceCm'], 35);
    expect(ticks[2]['facePresent'], isNull);
  });

  test(
      'pause and resume record causes and paused time; paused seconds are not ticks',
      () async {
    final e = engine(plannedMinutes: 5);
    await e.start();
    await runSeconds(e, 3);
    await e.pause(PauseCause.child);
    expect(e.state, SessionState.paused);
    expect(driver.pauses, 1);
    clock.advance(const Duration(seconds: 7));
    await e.tick(const EngineStatsSample(playbackPositionMs: 3000));
    expect(e.elapsedSeconds, 3, reason: 'ticks while paused are ignored');
    await e.resume();
    expect(e.state, SessionState.playing);
    await runSeconds(e, 2);
    await e.end(EndReason.parentStopped);
    await ledger.flush();
    final rows = ledger.allEvents();
    final paused =
        rows.firstWhere((r) => r.type == EventType.sessionPaused).payload;
    final resumed =
        rows.firstWhere((r) => r.type == EventType.sessionResumed).payload;
    final ended = rows.last.payload;
    expect(paused['cause'], 'child');
    expect(resumed['pausedForMs'], 7000);
    expect(ended['pausedSeconds'], 7);
    expect(ended['pauseCount'], 1);
    expect(ended['elapsedSeconds'], 5);
    expect(ended['endReason'], 'parentStopped');
    expect(e.pauseCount, 1);
  });

  test(
      'an interruption resumed within 10 minutes continues; later it ends the block',
      () async {
    final e = engine(plannedMinutes: 5);
    await e.start();
    await runSeconds(e, 2);
    await e.pause(PauseCause.background);
    expect(e.state, SessionState.interrupted);
    clock.advance(const Duration(minutes: 9));
    await e.resume();
    expect(e.state, SessionState.playing);
    await e.pause(PauseCause.call);
    clock.advance(const Duration(minutes: 10, seconds: 1));
    await e.resume();
    expect(e.state, SessionState.ended);
    expect(e.endReason, EndReason.interruptedTimeout);
    await ledger.flush();
    expect(ledger.allEvents().last.payload['pausedSeconds'], 540,
        reason: 'the unresumed pause is not counted');
  });

  test('distance out of range for 30 s pauses the block', () async {
    final e = engine(plannedMinutes: 5);
    await e.start();
    for (var i = 0; i < 31; i++) {
      e.attentionSample(facePresent: true, distanceCm: 10, confidence: 0.9);
      await runSeconds(e, 1);
      await e.checkDistance();
    }
    expect(e.state, SessionState.paused);
    await ledger.flush();
    final rows = ledger.allEvents();
    expect(rows.last.type, EventType.sessionPaused);
    expect(rows.last.payload['cause'], 'distanceOutOfRange');
    expect(rows.any((r) => r.type == EventType.geometryChanged), isTrue);
  });

  test(
      'mask rotation picks style and seed from the session stream and cross-fades',
      () async {
    final e = engine(
      plannedMinutes: 5,
      maskPolicy: const MaskPolicy(
          coverageFraction: 0.25,
          featureSizeDeg: 3,
          softEdgeDeg: 0.3,
          rotationSeconds: 5,
          crossFadeSeconds: 2,
          styles: ['bars', 'patches']),
    );
    await e.start();
    final firstSeed = e.maskSeed;
    expect(['bars', 'patches'], contains(e.maskStyle.name));
    await runSeconds(e, 5);
    expect(e.maskSeed, isNot(firstSeed));
    expect(driver.uploads.length, 2);
    final afterRotation = driver.params.last;
    final mask = afterRotation['mask']! as Map<String, Object?>;
    expect(mask['previousTextureId'], 1);
    expect(mask['textureId'], 2);
    expect(mask['crossFade'], 0.0);
    await runSeconds(e, 2);
    final faded = driver.params.last['mask']! as Map<String, Object?>;
    expect(faded['crossFade'], 1.0);
    expect(faded['previousTextureId'], isNull);
    await ledger.flush();
    final rotated = ledger
        .allEvents()
        .firstWhere((r) => r.type == EventType.maskRotated)
        .payload;
    expect(rotated['fromSeed'], firstSeed);
    expect(rotated['toSeed'], e.maskSeed);
    // Same seeds for the same session: the stream is deterministic.
    final again = engine(
        plannedMinutes: 5,
        maskPolicy: const MaskPolicy(
            coverageFraction: 0.25,
            featureSizeDeg: 3,
            softEdgeDeg: 0.3,
            rotationSeconds: 5,
            crossFadeSeconds: 2,
            styles: ['bars', 'patches']));
    await again.start();
    expect(again.maskSeed, firstSeed);
  });

  test('illegal transitions throw and end is idempotent', () async {
    final e = engine();
    expect(() => e.pause(PauseCause.child), throwsStateError);
    expect(() => e.resume(), throwsStateError);
    await e.start();
    expect(() => e.start(), throwsStateError);
    await e.end(EndReason.childStopped);
    await e.end(EndReason.parentStopped);
    expect(e.endReason, EndReason.childStopped);
  });

  test('session plan proposes blocks from remaining minutes', () {
    expect(
        planBlockMinutes(prescription: prescription, attentiveSecondsToday: 0),
        30);
    expect(
        planBlockMinutes(
            prescription: prescription, attentiveSecondsToday: 40 * 60),
        20);
    expect(
        planBlockMinutes(
            prescription: prescription, attentiveSecondsToday: 50 * 60),
        10,
        reason: 'short final block');
    expect(
        planBlockMinutes(
            prescription: prescription, attentiveSecondsToday: 57 * 60),
        isNull);
    expect(
        planBlockMinutes(
            prescription: prescription, attentiveSecondsToday: 60 * 60),
        isNull);
  });

  test('prescription examples parse, round-trip and validate; follow-up rule',
      () {
    for (final name in ['local_ramp.json', 'clinician_fixed.json']) {
      final json = readJson('Specs/schemas/examples/valid/prescription/$name');
      final rx = Prescription.fromJson(json);
      expect(
          SpecSchemas.instance
              .validate('prescription.schema.json', rx.toJson()),
          isEmpty,
          reason: name);
      expect(rx.isValidOn('2027-01-12'), isTrue);
      expect(rx.isValidOn('2027-01-09'), isFalse);
      expect(rx.isFollowUpOverdue('2027-02-20'), isFalse);
      expect(rx.isFollowUpOverdue('2027-02-22'), isTrue,
          reason: '7 Feb plus 14 days grace');
    }
  });

  test('amblyopic channel follows the glasses', () {
    expect(
        amblyopicChannelFor(
            amblyopicEye: 'left', leftFilter: 'red', rightFilter: 'cyan'),
        'red');
    expect(
        amblyopicChannelFor(
            amblyopicEye: 'right', leftFilter: 'red', rightFilter: 'cyan'),
        'cyan');
    expect(
        amblyopicChannelFor(
            amblyopicEye: 'right', leftFilter: 'red', rightFilter: 'blue'),
        'cyan');
    expect(
        amblyopicChannelFor(
            amblyopicEye: 'left', leftFilter: 'cyan', rightFilter: 'red'),
        'cyan');
  });
}
