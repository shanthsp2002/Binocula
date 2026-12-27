/// Kernel behaviour: manifest validation and Kit range, the kill switch,
/// migrate and register isolation, undeclared-extension enforcement,
/// capability resolution with Core defaults and duplicates, publishing
/// rules (validation, core-only events, AttentionSample not persisted), the
/// bus watchdog, and the isolation test: a session runs unaffected with a
/// misbehaving feature loaded.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';

/// A configurable test feature.
final class TestFeature implements Feature {
  TestFeature({
    required String id,
    this.kitRange = '^1.0.0',
    Set<ExtensionPoint> extensionPoints = const {},
    Set<EventType> publishes = const {},
    Set<EventType> subscribes = const {},
    Set<StageId> stages = const {},
    Set<Capability> provided = const {},
    Set<Capability> required = const {},
    this.onMigrate,
    this.onRegister,
    this.schemaVersion = 1,
  })  : _id = id,
        _extensionPoints = extensionPoints,
        _publishes = publishes,
        _subscribes = subscribes,
        _stages = stages,
        _provided = provided,
        _required = required;

  final String _id;
  final String kitRange;
  final Set<ExtensionPoint> _extensionPoints;
  final Set<EventType> _publishes;
  final Set<EventType> _subscribes;
  final Set<StageId> _stages;
  final Set<Capability> _provided;
  final Set<Capability> _required;
  final int schemaVersion;
  Future<void> Function(int? from, FeatureStore store)? onMigrate;
  void Function(FeatureRegistry r, FeatureContext c)? onRegister;
  FeatureContext? context;
  bool disposed = false;
  final List<KitEvent> received = <KitEvent>[];

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: _id,
        version: '0.1.0',
        kitRange: kitRange,
        displayName: 'Test $_id',
        extensionPoints: _extensionPoints,
        publishes: _publishes,
        subscribes: _subscribes,
        stages: _stages,
        capabilitiesProvided: _provided,
        capabilitiesRequired: _required,
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: false,
        childFacing: false,
        schemaVersion: schemaVersion,
      );

  @override
  Future<void> migrate(int? from, FeatureStore store) async =>
      onMigrate?.call(from, store);

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    this.context = context;
    onRegister?.call(registry, context);
  }

  @override
  Future<void> dispose() async => disposed = true;
}

final class AttentionEvent extends KitEvent {
  AttentionEvent(this.facePresent) : super(EventType.attentionSample);
  final bool facePresent;
  @override
  Map<String, Object?> toJson() =>
      {'facePresent': facePresent, 'confidence': 0.9};
}

final class AdverseEvent extends KitEvent {
  AdverseEvent(this.payload) : super(EventType.adverseEventReported);
  final Map<String, Object?> payload;
  @override
  Map<String, Object?> toJson() => payload;
}

final class TickEvent extends KitEvent {
  TickEvent() : super(EventType.sessionTick);
  @override
  Map<String, Object?> toJson() =>
      {'seq': 0, 'playbackPositionMs': 0, 'contrastPercent': 20, 'maskSeed': 1};
}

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
  late CoreDatabase db;
  late Ledger ledger;
  late FakeClock clock;
  late List<String> log;
  late SpecSchemaValidator validator;

  Kernel kernel({Map<Capability, Object> defaults = const {}}) => Kernel(
        database: db,
        ledger: ledger,
        clock: clock,
        validator: validator,
        coreDefaults: defaults,
        logSink: (level, tag, msg, fields) =>
            log.add('$level $tag $msg ${fields ?? ''}'),
      );

  setUpAll(() {
    // Every schema file: the event definitions reference session, common
    // and others by file name, as the app's bundled assets do.
    final dir = Directory('${repoRoot().path}/Specs/schemas');
    validator = SpecSchemaValidator({
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('.schema.json'))
          f.uri.pathSegments.last:
              readJson('Specs/schemas/${f.uri.pathSegments.last}'),
    });
  });

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 100000);
    ledger = Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
    await ledger.open();
    log = <String>[];
  });

  tearDown(() => db.close());

  group('loading', () {
    test('a valid feature is migrated, registered and recorded enabled',
        () async {
      int? migratedFrom = -1;
      final f = TestFeature(
          id: 'f_ok',
          onMigrate: (from, store) async {
            migratedFrom = from;
            await store.set('hello', 'world');
          });
      final k = kernel();
      await k.loadFeatures([f]);
      expect(k.featureById('f_ok')!.status, FeatureStatus.enabled);
      expect(migratedFrom, isNull);
      expect(db.versionOf('f_f_ok'), 1);
      expect(await f.context!.store.get('hello'), 'world');
      expect(k.featureStates.read('f_ok')!.enabled, isTrue);
      // Second launch: migrate sees the stored version.
      final k2 = kernel();
      final f2 = TestFeature(
          id: 'f_ok', onMigrate: (from, _) async => migratedFrom = from);
      await k2.loadFeatures([f2]);
      expect(migratedFrom, 1);
    });

    test('kit range outside the running Kit disables with kitIncompatible',
        () async {
      final k = kernel();
      await k.loadFeatures([
        TestFeature(id: 'f_old', kitRange: '^0.9.0'),
        TestFeature(id: 'f_new', kitRange: '>=2.0.0 <3.0.0'),
        TestFeature(id: 'f_fine', kitRange: '>=1.0.0 <2.0.0')
      ]);
      expect(
          k.featureById('f_old')!.disableReason, DisableReason.kitIncompatible);
      expect(
          k.featureById('f_new')!.disableReason, DisableReason.kitIncompatible);
      expect(k.featureById('f_fine')!.status, FeatureStatus.enabled);
      expect(k.featureStates.read('f_old')!.lastError,
          startsWith('kitIncompatible'));
      expect(k.featureStates.read('f_old')!.enabled, isTrue,
          reason: 'retried next launch');
    });

    test('an invalid manifest is disabled and never migrated', () async {
      var migrated = false;
      final f = TestFeature(
          id: 'Bad Id!', onMigrate: (_, __) async => migrated = true);
      final k = kernel();
      await k.loadFeatures(
          [f, TestFeature(id: 'f_dup'), TestFeature(id: 'f_dup')]);
      expect(k.featureById('Bad Id!')!.disableReason,
          DisableReason.invalidManifest);
      expect(migrated, isFalse);
      final dups = k.features.where((f) => f.id == 'f_dup').toList();
      expect(dups[0].status, FeatureStatus.enabled);
      expect(dups[1].disableReason, DisableReason.invalidManifest);
    });

    test('the kill switch persists and skips migrate and register', () async {
      var touched = false;
      final k = kernel();
      await k.loadFeatures([TestFeature(id: 'f_kill')]);
      k.setKillSwitch('f_kill', enabled: false);
      expect(k.featureById('f_kill')!.status, FeatureStatus.disabled);
      final k2 = kernel();
      await k2.loadFeatures([
        TestFeature(
            id: 'f_kill',
            onMigrate: (_, __) async => touched = true,
            onRegister: (_, __) => touched = true)
      ]);
      expect(k2.featureById('f_kill')!.disableReason, DisableReason.killSwitch);
      expect(touched, isFalse);
      k2.setKillSwitch('f_kill', enabled: true);
      final k3 = kernel();
      await k3.loadFeatures([TestFeature(id: 'f_kill')]);
      expect(k3.featureById('f_kill')!.status, FeatureStatus.enabled);
    });

    test('a throw in migrate or register disables only that feature', () async {
      final good = TestFeature(
          id: 'f_good',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.sessionTick});
      good.onRegister =
          (r, c) => r.on(EventType.sessionTick, good.received.add);
      final badMigrate = TestFeature(
          id: 'f_badm', onMigrate: (_, __) async => throw StateError('boom'));
      final badRegister = TestFeature(
          id: 'f_badr', onRegister: (_, __) => throw ArgumentError('nope'));
      final k = kernel();
      await k.loadFeatures([badMigrate, good, badRegister]);
      expect(
          k.featureById('f_badm')!.disableReason, DisableReason.migrateFailed);
      expect(
          k.featureById('f_badr')!.disableReason, DisableReason.registerFailed);
      expect(k.featureById('f_good')!.status, FeatureStatus.enabled);
      await Future<void>.delayed(Duration.zero);
      expect(badMigrate.disposed, isTrue);
      expect(badRegister.disposed, isTrue);
      expect(good.disposed, isFalse);
      k.record(EventType.sessionTick, TickEvent().toJson());
      await k.bus.drain();
      expect(good.received.length, 1);
    });

    test(
        'using an undeclared extension point, event, stage or capability disables',
        () async {
      final noPoint = TestFeature(
          id: 'f_a', onRegister: (r, _) => r.on(EventType.sessionTick, (_) {}));
      final wrongEvent = TestFeature(
          id: 'f_b',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.sessionEnded},
          onRegister: (r, _) => r.on(EventType.sessionTick, (_) {}));
      final wrongStage = TestFeature(
          id: 'f_c',
          extensionPoints: {ExtensionPoint.stageHandle},
          stages: {StageId.vignette},
          onRegister: (r, _) => r.stage(StageId.fixationBlur));
      final wrongCap = TestFeature(
          id: 'f_d',
          extensionPoints: {ExtensionPoint.capabilityProvider},
          provided: {Capability.gaze},
          onRegister: (r, _) => r.provide(Capability.presence, Object()));
      final k = kernel();
      await k.loadFeatures([noPoint, wrongEvent, wrongStage, wrongCap]);
      for (final id in ['f_a', 'f_b', 'f_c', 'f_d']) {
        expect(
            k.featureById(id)!.disableReason, DisableReason.undeclaredExtension,
            reason: id);
      }
      expect(k.featureById('f_c')!.detail, 'stage fixationBlur');
    });
  });

  group('capabilities', () {
    test(
        'Core defaults satisfy requirements; a feature provider replaces the default',
        () async {
      final defaultDistance = Object();
      final provider = TestFeature(
          id: 'f_gaze',
          extensionPoints: {ExtensionPoint.capabilityProvider},
          provided: {Capability.distance, Capability.presence});
      final impl = Object();
      provider.onRegister = (r, _) {
        r.provide(Capability.distance, impl);
        r.provide(Capability.presence, impl);
      };
      final consumer = TestFeature(
          id: 'f_cons', required: {Capability.distance, Capability.presence});
      final k = kernel(defaults: {Capability.distance: defaultDistance});
      await k.loadFeatures([provider, consumer]);
      expect(k.featureById('f_cons')!.status, FeatureStatus.enabled);
      expect(k.capabilities.resolve<Object>(Capability.distance), same(impl));
      expect(k.capabilities.providerOf(Capability.presence)!.ownerId, 'f_gaze');
      // Disabling the provider restores the default and unmets presence.
      k.setKillSwitch('f_gaze', enabled: false);
      expect(k.capabilities.resolve<Object>(Capability.distance),
          same(defaultDistance));
      expect(k.capabilities.has(Capability.presence), isFalse);
    });

    test(
        'an unmet requirement disables, and the second provider of a capability is disabled',
        () async {
      final a = TestFeature(
          id: 'f_a',
          extensionPoints: {ExtensionPoint.capabilityProvider},
          provided: {Capability.sync},
          onRegister: (r, _) => r.provide(Capability.sync, Object()));
      final b = TestFeature(
          id: 'f_b',
          extensionPoints: {ExtensionPoint.capabilityProvider},
          provided: {Capability.sync},
          onRegister: (r, _) => r.provide(Capability.sync, Object()));
      final needsAcuity =
          TestFeature(id: 'f_c', required: {Capability.acuityCheck});
      final k = kernel();
      await k.loadFeatures([a, b, needsAcuity]);
      expect(k.featureById('f_a')!.status, FeatureStatus.enabled);
      expect(k.featureById('f_b')!.disableReason,
          DisableReason.duplicateCapability);
      expect(
          k.featureById('f_c')!.disableReason, DisableReason.unmetCapability);
      expect(k.featureById('f_c')!.detail, 'acuityCheck');
    });

    test('disabling a provider cascades to features that required it',
        () async {
      final provider = TestFeature(id: 'f_p', extensionPoints: {
        ExtensionPoint.capabilityProvider,
        ExtensionPoint.eventPublish
      }, provided: {
        Capability.acuityCheck
      }, publishes: {
        EventType.adverseEventReported
      });
      provider.onRegister = (r, c) {
        r.provide(Capability.acuityCheck, Object());
        c.publish(TickEvent()); // core-only: disables f_p during register
      };
      final consumer =
          TestFeature(id: 'f_q', required: {Capability.acuityCheck});
      final k = kernel();
      await k.loadFeatures([provider, consumer]);
      expect(k.featureById('f_p')!.disableReason,
          DisableReason.undeclaredExtension);
      expect(
          k.featureById('f_q')!.disableReason, DisableReason.unmetCapability);
    });
  });

  group('publishing', () {
    test(
        'a declared event is validated, ledgered with the feature as source, and delivered',
        () async {
      final pub = TestFeature(
          id: 'f_pub',
          extensionPoints: {ExtensionPoint.eventPublish},
          publishes: {EventType.adverseEventReported});
      final sub = TestFeature(
          id: 'f_sub',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.adverseEventReported});
      sub.onRegister =
          (r, _) => r.on(EventType.adverseEventReported, sub.received.add);
      final k = kernel();
      await k.loadFeatures([pub, sub]);
      final payload = {
        'reportId': '7a2d1d3e-0000-4000-8000-00000000ae01',
        'kind': 'headache',
        'severity': 'mild',
        'reportedBy': 'parent',
      };
      pub.context!.publish(AdverseEvent(payload));
      expect(() => pub.context!.publish(AdverseEvent({'kind': 'headache'})),
          throwsA(isA<InvalidEventError>()));
      await k.bus.drain();
      await ledger.flush();
      final rows = ledger.allEvents();
      expect(rows.length, 1);
      expect(rows.single.source, 'f_pub');
      expect(rows.single.type, EventType.adverseEventReported);
      expect(sub.received.single,
          isA<BusEvent>().having((e) => e.seq, 'seq', rows.single.seq));
      expect(pub.context!.store, isA<NamespacedStore>());
    });

    test('AttentionSample is delivered but not persisted', () async {
      final pub = TestFeature(
          id: 'f_gaze',
          extensionPoints: {ExtensionPoint.eventPublish},
          publishes: {EventType.attentionSample});
      final sub = TestFeature(
          id: 'f_sub',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.attentionSample});
      sub.onRegister =
          (r, _) => r.on(EventType.attentionSample, sub.received.add);
      final k = kernel();
      await k.loadFeatures([pub, sub]);
      pub.context!.publish(AttentionEvent(true));
      await k.bus.drain();
      await ledger.flush();
      expect(ledger.allEvents(), isEmpty);
      expect(sub.received.length, 1);
      expect((sub.received.single as BusEvent).seq, -1);
    });

    test('publishing an undeclared or core-only event disables the feature',
        () async {
      final undeclared = TestFeature(
          id: 'f_u',
          extensionPoints: {ExtensionPoint.eventPublish},
          publishes: {EventType.attentionSample});
      final k = kernel();
      await k.loadFeatures([undeclared]);
      expect(() => undeclared.context!.publish(AdverseEvent({})),
          throwsA(isA<UndeclaredExtensionError>()));
      expect(k.featureById('f_u')!.disableReason,
          DisableReason.undeclaredExtension);
      expect(() => undeclared.context!.publish(AttentionEvent(true)),
          throwsStateError,
          reason: 'disabled features cannot publish');
    });

    test('Core publishing validates payloads too', () {
      final k = kernel();
      expect(() => k.record(EventType.sessionTick, {'seq': 'x'}),
          throwsA(isA<InvalidEventError>()));
    });
  });

  group('bus watchdog', () {
    test(
        'slow handlers are logged; three cancellations disable; one feature never blocks another',
        () async {
      final slow = TestFeature(
          id: 'f_slow',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.sessionTick});
      final fast = TestFeature(
          id: 'f_fast',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.sessionTick});
      final completers = <Completer<void>>[];
      slow.onRegister =
          (r, _) => (r as dynamic).onAsync(EventType.sessionTick, (KitEvent e) {
                final c = Completer<void>();
                completers.add(c);
                return c.future;
              });
      fast.onRegister =
          (r, _) => r.on(EventType.sessionTick, fast.received.add);
      // Short watchdog thresholds so the test is quick.
      final k = Kernel(
        database: db,
        ledger: ledger,
        clock: SystemClock(),
        logSink: (level, tag, msg, fields) => log.add('$level $tag $msg'),
        handlerSlowMs: 5,
        handlerCancelMs: 40,
      );
      await k.loadFeatures([slow, fast]);
      for (var i = 0; i < 3; i++) {
        k.record(EventType.sessionTick, TickEvent().toJson());
      }
      await k.bus.drain();
      expect(fast.received.length, 3,
          reason: 'the fast feature got every event while the slow one hung');
      expect(k.featureById('f_slow')!.disableReason, DisableReason.watchdog);
      expect(log.where((l) => l.contains('handler cancelled')).length, 3);
      expect(k.bus.subscriptionCount('f_slow'), 0);
      for (final c in completers) {
        c.complete();
      }
    });

    test('a throwing handler is logged and does not affect other subscribers',
        () async {
      final thrower = TestFeature(
          id: 'f_t',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.sessionTick});
      thrower.onRegister =
          (r, _) => r.on(EventType.sessionTick, (_) => throw StateError('bad'));
      final ok = TestFeature(
          id: 'f_o',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.sessionTick});
      ok.onRegister = (r, _) => r.on(EventType.sessionTick, ok.received.add);
      final k = kernel();
      await k.loadFeatures([thrower, ok]);
      k.record(EventType.sessionTick, TickEvent().toJson());
      await k.bus.drain();
      expect(ok.received.length, 1);
      expect(k.featureById('f_t')!.status, FeatureStatus.enabled);
      expect(log.any((l) => l.contains('handler threw')), isTrue);
    });

    test('events reach a feature in publication order', () async {
      final f = TestFeature(
          id: 'f_ord',
          extensionPoints: {ExtensionPoint.eventSubscribe},
          subscribes: {EventType.sessionTick, EventType.sessionPaused});
      f.onRegister = (r, _) {
        r.on(EventType.sessionTick, f.received.add);
        r.on(EventType.sessionPaused, f.received.add);
      };
      final k = kernel();
      await k.loadFeatures([f]);
      k.record(EventType.sessionTick, TickEvent().toJson());
      k.record(EventType.sessionPaused, {'cause': 'child'});
      k.record(EventType.sessionTick, TickEvent().toJson());
      await k.bus.drain();
      expect(f.received.map((e) => e.type), [
        EventType.sessionTick,
        EventType.sessionPaused,
        EventType.sessionTick
      ]);
    });
  });

  group('stages', () {
    test('a declared stage handle routes to the controller', () async {
      final f = TestFeature(
          id: 'f_blur',
          extensionPoints: {ExtensionPoint.stageHandle},
          stages: {StageId.fixationBlur});
      late StageHandle h;
      f.onRegister = (r, _) => h = r.stage(StageId.fixationBlur);
      final k = kernel();
      await k.loadFeatures([f]);
      final ctl = k.stageController as RecordingStageController;
      expect(h.isActive, isFalse);
      h.enable({'radiusPx': 10});
      expect(h.isActive, isTrue);
      expect(ctl.enabled[StageId.fixationBlur], {'radiusPx': 10});
      h.update({'radiusPx': 12});
      expect(ctl.enabled[StageId.fixationBlur], {'radiusPx': 12});
      ctl.markDropped(StageId.fixationBlur);
      expect(h.isActive, isFalse);
      h.disable();
      expect(ctl.enabled, isEmpty);
    });
  });

  test(
      'isolation: a full session runs unaffected with a misbehaving feature loaded',
      () async {
    final hostile = TestFeature(
        id: 'f_hostile',
        extensionPoints: {ExtensionPoint.eventSubscribe},
        subscribes: {EventType.sessionTick, EventType.sessionStarted});
    hostile.onRegister = (r, _) {
      r.on(EventType.sessionStarted, (_) => throw StateError('crash on start'));
      r.on(EventType.sessionTick, (_) => throw StateError('crash on tick'));
    };
    final k = kernel();
    await k.loadFeatures([hostile]);
    final geometryConst = TherapyGeometry.fromJson(
        readJson('Specs/devices/therapy_geometry.json'));
    final profiles = DisplayProfiles.fromJson(
        readJson('Specs/devices/display_profiles.json'));
    final device = DeviceGeometry.fromProfile(profiles.byId('iphone_12')!,
        deviceId: 'dev_1',
        geometryVersion: geometryConst.version,
        updatedAt: '2027-01-12T16:00:00.000Z');
    final rx = Prescription.fromJson(
        readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));
    final engine = SessionEngine(
      config: SessionConfig(
        sessionId: '7a2d1d3e-0000-4000-8000-00000000abcd',
        childId: rx.childId,
        prescription: rx,
        contrastState: const ContrastState(
            date: '2027-01-12',
            fellowContrastPercent: 20,
            previousPercent: null,
            policyType: 'ramp',
            reason: ContrastReason.initial,
            qualifyingMinutesObserved: null),
        geometry: GeometryService(geometryConst, device),
        plannedMinutes: 1,
        amblyopicEye: 'left',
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
    for (var i = 0; i < 60; i++) {
      clock.advance(const Duration(seconds: 1));
      await engine.tick(EngineStatsSample(playbackPositionMs: i * 1000));
    }
    expect(engine.state, SessionState.ended);
    expect(engine.endReason, EndReason.completed);
    await k.shutdown();
    final rows = ledger.allEvents();
    expect(rows.where((r) => r.type == EventType.sessionTick).length, 60);
    expect(ledger.verify().integrity, LedgerIntegrity.ok);
    expect(
        k.featureById('f_hostile')!.disableReason, DisableReason.handlerFailed,
        reason: '61 throws exceed the limit of 20');
  });

  test('semver ranges parse as the schema allows', () {
    expect(SemverRange.parse('^1.0.0').allows(Semver.parse('1.9.9')), isTrue);
    expect(SemverRange.parse('^1.0.0').allows(Semver.parse('2.0.0')), isFalse);
    expect(SemverRange.parse('^0.2.0').allows(Semver.parse('0.2.5')), isTrue);
    expect(SemverRange.parse('^0.2.0').allows(Semver.parse('0.3.0')), isFalse);
    expect(SemverRange.parse('>=1.2.0 <1.5.0').allows(Semver.parse('1.4.9')),
        isTrue);
    expect(() => SemverRange.parse('~1.0.0'), throwsFormatException);
    expect(Semver.parse('1.2.3'), const Semver(1, 2, 3));
  });
}
