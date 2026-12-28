/// F9 Binocular Games inside the Core Kernel.
///
/// Proves: a game runs inside a Core session, takes the session's fellow
/// contrast from the ledgered SessionStarted event, draws its sizes with
/// the Core's session geometry, drives the vignette through the Core's
/// stage controller, and is closed by the Core's SessionEnded; dose is
/// ledgered by the Core exactly as for video (the game adds no events);
/// a child under seven is offered nothing; the kill switch detaches it.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f9_games/f9_games.dart';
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
    rx = Prescription.fromJson(
        readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));
  });

  tearDown(() => db.close());

  SessionEngine engine(Kernel k, GeometryService geometry,
          {int minutes = 10}) =>
      SessionEngine(
        config: SessionConfig(
          sessionId: newId(),
          childId: child.id,
          prescription: rx,
          contrastState: const ContrastState(
              date: '2027-01-12',
              fellowContrastPercent: 25,
              previousPercent: null,
              policyType: 'ramp',
              reason: ContrastReason.initial,
              qualifyingMinutesObserved: null),
          geometry: geometry,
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

  test('a game inside a Core session: contrast, geometry, vignette, dose, end',
      () async {
    final stages = RecordingStageController();
    final k = Kernel(
        database: db,
        ledger: ledger,
        clock: clock,
        validator: validator,
        stageController: stages);
    final f9 = F9GamesFeature(childAgeYears: 8);
    await k.loadFeatures([f9]);
    expect(k.featureById('f9_games')!.status, FeatureStatus.enabled);
    expect(await f9.startGame('balloon_pop'), isNull, reason: 'no session');

    final geometry = GeometryService(geometryConst, device)
      ..addDistanceSample(40, 1.0, 0);
    final e = engine(k, geometry);
    k.sensors.attach(e);
    await e.start();
    await k.bus.drain();
    expect(f9.inSession, isTrue);

    final p = (await f9.startGame('balloon_pop'))!;
    expect(p.fellowContrast, 0.25, reason: 'from the ledgered SessionStarted');
    final round = p.startRound();
    final target = round.elements.firstWhere((x) => x.role == 'target');
    expect(target.sizePx, closeTo(geometry.pxPerDeg * 3.0, 1e-9),
        reason: 'sized with the Core session geometry');
    expect(round.elements.firstWhere((x) => x.role == 'cursor').contrast, 0.25);
    expect(stages.isActive(StageId.vignette), isTrue,
        reason: 'through the Core stage controller');
    // Half a minute of play, ticked by the Core like any block.
    for (var i = 0; i < 30; i++) {
      clock.advance(const Duration(seconds: 1));
      await e.tick(EngineStatsSample(playbackPositionMs: (i + 1) * 1000));
    }
    p.endRound(const RoundResult(
        hits: 6, misses: 0, hazardsHit: 0, durationMs: 30000));
    expect(stages.isActive(StageId.vignette), isFalse);
    p.startRound();
    expect(stages.isActive(StageId.vignette), isTrue);
    // The Core ends the block with the game mid-round.
    await e.end(EndReason.parentStopped);
    await k.bus.drain();
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(f9.play, isNull);
    expect(f9.inSession, isFalse);
    expect(stages.isActive(StageId.vignette), isFalse,
        reason: 'closed with the session');
    k.sensors.detach();
    final card = f9.sessionEndCard();
    expect(card.played.single.gameId, 'balloon_pop');
    expect(card.played.single.finalLevel, 2);
    expect(card.unvalidatedNotice, isTrue);
    expect((await f9.history()).single.single.rounds, 1);

    // Dose: the Core ledgered the block; the game added no events.
    await ledger.flush();
    final events = ledger.allEvents();
    expect(events.where((r) => r.source != 'core'), isEmpty);
    final ended = events.where((r) => r.type == EventType.sessionEnded).single;
    expect(ended.payload['elapsedSeconds'], 30,
        reason: 'dose is ticked seconds, the same as video');
    for (final r in events) {
      expect(validator.validateEvent(r.type, r.payload), isEmpty);
    }
    expect(ledger.verify().integrity, LedgerIntegrity.ok);

    // Kill switch: the feature is detached from the bus.
    k.setKillSwitch('f9_games', enabled: false);
    final e2 = engine(k, geometry);
    await e2.start();
    await k.bus.drain();
    expect(f9.inSession, isFalse, reason: 'no longer told about sessions');
    await e2.end(EndReason.parentStopped);
    await k.shutdown();
  });

  test('a child under seven is offered no games', () async {
    final k = Kernel(
        database: db, ledger: ledger, clock: clock, validator: validator);
    final f9 = F9GamesFeature(childAgeYears: 5);
    await k.loadFeatures([f9]);
    expect(k.featureById('f9_games')!.status, FeatureStatus.enabled);
    expect(f9.games, isEmpty);
    final geometry = GeometryService(geometryConst, device);
    final e = engine(k, geometry);
    await e.start();
    await k.bus.drain();
    expect(await f9.startGame('balloon_pop'), isNull);
    await e.end(EndReason.parentStopped);
    await k.shutdown();
  });
}
