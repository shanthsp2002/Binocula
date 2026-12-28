/// Booting the Core (app-shell-plan.md, workstream A): storage, keys, the
/// ledger, device geometry, the schema validator and the Kernel, wired the
/// one way the design describes. The Flutter app supplies the ports and
/// calls [Bootstrap.start] once at launch.
library;

import 'dart:async';
import 'dart:convert';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';

import 'engine_driver.dart';
import 'ports.dart';

/// How strictly event payloads are checked (plan, decision table).
enum ValidationMode {
  /// Every payload against the bundled schemas (`dev` and `pilot`).
  strict,

  /// Shapes trusted (`release`, once the suites prove them).
  permissive,
}

/// Everything [Bootstrap.start] needs.
final class BootstrapConfig {
  /// Creates a configuration.
  const BootstrapConfig({
    required this.databasePath,
    required this.specs,
    required this.device,
    required this.keyStore,
    required this.clock,
    required this.notifications,
    this.encryptionKey,
    this.validation = ValidationMode.strict,
    this.logSink = silentLogSink,
    this.appVersion = coreVersion,
  });

  /// SQLite file, or `:memory:` in tests.
  final String databasePath;

  /// Bundled specification assets.
  final SpecAssets specs;

  /// This device as the platform reports it.
  final DeviceDescription device;

  /// Platform secure storage.
  final KeyStore keyStore;

  /// Wall and monotonic time.
  final KitClock clock;

  /// Local notifications.
  final NotificationBackend notifications;

  /// SQLCipher key from secure storage; null only in tests.
  final String? encryptionKey;

  /// Payload validation.
  final ValidationMode validation;

  /// Where Kernel logs go.
  final LogSink logSink;

  /// Reported in session records.
  final String appVersion;
}

/// The booted Core, handed to the screens and the coordinator.
final class AppRuntime {
  AppRuntime._({
    required this.config,
    required this.database,
    required this.keys,
    required this.ledger,
    required this.kernel,
    required this.profiles,
    required this.therapyGeometry,
    required this.deviceGeometry,
    required this.validator,
    required this.specValidator,
    required this.settings,
    required this.localContent,
    required this.prescriptions,
    required this.contrastStates,
    required this.stages,
    required this.parentGate,
    required DeferredPrescriptionProvider deferredPrescriptions,
  }) : _deferred = deferredPrescriptions;

  /// The configuration booted from.
  final BootstrapConfig config;

  /// The store.
  final CoreDatabase database;

  /// Per-install keys.
  final InstallKeys keys;

  /// The dose ledger, open.
  final Ledger ledger;

  /// The Kernel, with no features loaded until [loadFeatures].
  final Kernel kernel;

  /// Known display profiles.
  final DisplayProfiles profiles;

  /// Therapy constants.
  final TherapyGeometry therapyGeometry;

  /// This device's geometry record.
  DeviceGeometry deviceGeometry;

  /// Payload validator the Kernel uses (strict or permissive).
  final SchemaValidator validator;

  /// The schema validator itself, always built: prescriptions are always
  /// checked against their schema whatever the payload mode.
  final SpecSchemaValidator specValidator;

  /// Core settings namespace.
  final NamespacedStore settings;

  /// Files the parent imported.
  final LocalContentSource localContent;

  /// Prescriptions.
  final PrescriptionStore prescriptions;

  /// Daily contrast decisions.
  final ContrastStateStore contrastStates;

  /// The app-wide stage controller.
  final ShellStageController stages;

  /// The parent gate.
  final ParentGate parentGate;

  final DeferredPrescriptionProvider _deferred;
  ChildProfile? _child;
  LocalPrescriptionProvider? _prescriptionProvider;
  SafetyPauseRegistry? _pauses;

  /// The child, once one exists.
  ChildProfile? get child => _child;

  /// The Core's prescription capability, once a child is bound.
  LocalPrescriptionProvider? get prescriptionProvider => _prescriptionProvider;

  /// Open safety pauses, once a child is bound.
  SafetyPauseRegistry? get pauses => _pauses;

  /// Today's date as the Core writes it.
  String today() => formatDate(config.clock.now().toUtc());

  /// Binds [child] (new from onboarding or restored at launch): the
  /// prescription provider, intake and the safety-pause registry attach to
  /// the Kernel. Call before [loadFeatures].
  void bindChild(ChildProfile child) {
    if (_child != null) throw StateError('a child is already bound');
    _child = child;
    ChildProfileStore(database).save(child);
    final provider = LocalPrescriptionProvider(prescriptions, settings,
        childId: child.id, today: today)
      ..sink = kernel;
    _prescriptionProvider = provider;
    _deferred.bind(provider);
    _pauses = SafetyPauseRegistry(database, childIdFor: (_) => child.id)
      ..attach(kernel);
    PrescriptionIntake(kernel, prescriptions,
            childId: child.id, validator: specValidator)
        .attach();
  }

  /// Loads [features] into the Kernel in order.
  Future<void> loadFeatures(List<Feature> features) =>
      kernel.loadFeatures(features);

  /// Records a device geometry the parent confirmed through calibration
  /// (F1 reports `measuredPxPerCm`; the Core keeps the profile numbers
  /// beside it).
  void confirmGeometry(DeviceGeometry geometry) {
    deviceGeometry = geometry;
    settings.setSync('device.geometry', canonicalJson(geometry.toJson()));
  }

  /// Flushes and closes everything.
  Future<void> shutdown() async {
    await kernel.shutdown();
    await _deferred.dispose();
    database.close();
  }
}

/// The Core's `prescription` capability from the first launch, before a
/// child exists: reports no prescription until [bind] hands it the real
/// provider, then delegates. The Kernel takes its Core defaults at
/// construction, so this is how a child created in onboarding reaches it.
final class DeferredPrescriptionProvider implements PrescriptionProvider {
  PrescriptionProvider? _inner;
  StreamSubscription<PrescriptionSummary>? _sub;
  // ignore: close_sinks, closed in dispose
  final StreamController<PrescriptionSummary> _changes =
      StreamController<PrescriptionSummary>.broadcast();

  /// Delegates to [provider] from now on.
  void bind(PrescriptionProvider provider) {
    _inner = provider;
    _sub = provider.changes.listen(_changes.add);
    final c = provider.current;
    if (c != null) _changes.add(c);
  }

  @override
  PrescriptionSummary? get current => _inner?.current;

  @override
  Stream<PrescriptionSummary> get changes => _changes.stream;

  @override
  Future<void> acknowledge(String id) async => _inner?.acknowledge(id);

  /// Releases the stream.
  Future<void> dispose() async {
    await _sub?.cancel();
    await _changes.close();
  }
}

/// Boots the Core.
abstract final class Bootstrap {
  /// Opens storage and keys, builds the ledger, geometry and Kernel; binds
  /// the stored child when there is one. Loads no features: the app builds
  /// its list with `FeatureSet` and calls [AppRuntime.loadFeatures].
  static Future<AppRuntime> start(BootstrapConfig config) async {
    final db = CoreDatabase.open(config.databasePath,
        encryptionKey: config.encryptionKey, migrations: coreMigrations);
    final keys = await InstallKeys.load(config.keyStore);
    final ledger = Ledger(db, config.keyStore, config.clock,
        installKeyFingerprint: keys.fingerprint);
    await ledger.open();

    final profiles = DisplayProfiles.fromJson(config.specs.displayProfiles);
    final geometry = TherapyGeometry.fromJson(config.specs.therapyGeometry);
    final settings = NamespacedStore(db, coreNamespace);
    final device = _deviceGeometry(config, profiles, geometry, settings);

    final spec = SpecSchemaValidator(config.specs.schemas);
    final validator = switch (config.validation) {
      ValidationMode.strict => spec,
      ValidationMode.permissive => const PermissiveValidator(),
    };
    final stages = ShellStageController();
    final deferred = DeferredPrescriptionProvider();
    final kernel = Kernel(
      database: db,
      ledger: ledger,
      clock: config.clock,
      validator: validator,
      coreDefaults: <Capability, Object>{Capability.prescription: deferred},
      stageController: stages,
      scheduler: CoreScheduler(config.notifications),
      keyStore: config.keyStore,
      logSink: config.logSink,
    );
    final local = LocalContentSource(settings);
    kernel.content.addSource(coreNamespace, local);

    final runtime = AppRuntime._(
      config: config,
      database: db,
      keys: keys,
      ledger: ledger,
      kernel: kernel,
      profiles: profiles,
      therapyGeometry: geometry,
      deviceGeometry: device,
      validator: validator,
      specValidator: spec,
      settings: settings,
      localContent: local,
      prescriptions: PrescriptionStore(db),
      contrastStates: ContrastStateStore(db),
      stages: stages,
      parentGate: ParentGate(config.keyStore, config.clock),
      deferredPrescriptions: deferred,
    );
    final stored = ChildProfileStore(db).all();
    if (stored.isNotEmpty) runtime.bindChild(stored.first);
    return runtime;
  }

  /// A confirmed record from a previous launch wins; otherwise the known
  /// profile for this model, with the platform's density beside it;
  /// otherwise the computed record for an unknown device (design 5.3).
  static DeviceGeometry _deviceGeometry(
    BootstrapConfig config,
    DisplayProfiles profiles,
    TherapyGeometry geometry,
    NamespacedStore settings,
  ) {
    final saved = settings.getSync('device.geometry');
    if (saved != null) {
      final record =
          DeviceGeometry.fromJson(jsonDecode(saved) as Map<String, Object?>);
      if (record.geometryVersion == geometry.version) return record;
    }
    final d = config.device;
    final now = config.clock.now().toUtc().toIso8601String();
    final profile = profiles.byId(d.modelId);
    if (profile != null) {
      return DeviceGeometry.fromProfile(profile,
          deviceId: d.modelId,
          geometryVersion: geometry.version,
          updatedAt: now,
          platformReportedPxPerCm: d.pxPerCm);
    }
    return DeviceGeometry.computed(
      geometry: geometry,
      deviceId: '${d.platform}_${d.modelId}',
      platform: d.platform,
      formFactor: d.formFactor,
      landscapePx: d.landscapePx,
      platformReportedPxPerCm: d.pxPerCm,
      refreshHz: d.refreshHz,
      updatedAt: now,
      tier: d.tier,
      maxNits: d.maxNits,
    );
  }
}
