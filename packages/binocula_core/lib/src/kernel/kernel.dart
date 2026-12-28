/// The Kernel (design section 5.1, KIT-1.0.md section 3): loads features,
/// enforces the Kit contract, and carries events between the Core and the
/// features.
///
/// Startup, in order, for the compile-time list of features the app passes:
///
/// 1. Validate every manifest against `feature_manifest.schema.json`, the
///    running Kit version and duplicate ids. Failures are recorded in
///    `core_feature_state` and the feature is skipped.
/// 2. Honour the kill-switch (`enabled = 0` with a `killSwitch` error).
/// 3. `migrate(from, store)` for each remaining feature, in list order; a
///    throw disables that feature only.
/// 4. `register(registry, context)` for each; a throw, or use of anything
///    the manifest does not declare, disables that feature only.
/// 5. Resolve capabilities: every required capability must be provided by
///    the Core or an enabled feature, else `unmetCapability`.
///
/// At runtime the Kernel is the [EventSink] for the Core's own modules (the
/// session engine publishes through it), validates and ledgers every event,
/// and fans it out on the [EventBus]. The watchdog rule from the Kit (three
/// cancelled handlers disable the feature) is applied here.
///
/// Nothing in this file touches Flutter; UI slots are registered through the
/// Session Shell in the app, which the Kernel exposes hooks for.
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

import '../common/clock.dart';
import '../ledger/ledger.dart';
import '../security/key_store.dart';
import '../store/database.dart';
import '../store/settings_store.dart';
import '../therapy/prescription_store.dart';
import 'capabilities.dart';
import 'content_catalog.dart';
import 'display_modes.dart';
import 'event_bus.dart';
import 'event_validator.dart';
import 'feature_state.dart';
import 'ledger_exporter.dart';
import 'scheduler.dart';
import 'semver.dart';
import 'sensor_hub.dart';
import 'stage_controller.dart';

/// Thrown into a feature when it uses something its manifest does not
/// declare. The Kernel also disables the feature.
final class UndeclaredExtensionError extends Error {
  /// Creates the error.
  UndeclaredExtensionError(this.featureId, this.what);

  /// The offending feature.
  final String featureId;

  /// What was used.
  final String what;

  @override
  String toString() =>
      'UndeclaredExtensionError: $featureId used undeclared $what';
}

/// Thrown by [FeatureContext.publish] on a payload that fails its schema.
final class InvalidEventError extends Error {
  /// Creates the error.
  InvalidEventError(this.type, this.errors);

  /// Event type.
  final EventType type;

  /// Schema errors.
  final List<String> errors;

  @override
  String toString() =>
      'InvalidEventError: ${type.schemaName}: ${errors.join('; ')}';
}

/// Structured on-device log line sink. The app routes it to its logger;
/// tests collect lines.
typedef LogSink = void Function(
    String level, String tag, String message, Map<String, Object?>? fields);

/// Default sink: prints nothing. The app installs its own.
void silentLogSink(
    String level, String tag, String message, Map<String, Object?>? fields) {}

/// Logger handed to a feature, tagged with its id.
final class KernelLogger implements KitLogger {
  /// Creates a logger for [tag].
  const KernelLogger(this.tag, this.sink);

  /// The feature id or `core`.
  final String tag;

  /// Where lines go.
  final LogSink sink;

  @override
  void info(String message, {Map<String, Object?>? fields}) =>
      sink('info', tag, message, fields);

  @override
  void warn(String message, {Map<String, Object?>? fields}) =>
      sink('warn', tag, message, fields);

  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      sink('error', tag, message, <String, Object?>{
        'error': error?.toString(),
        'stackTrace': stackTrace?.toString()
      });
}

/// Events the Core alone may publish (KIT-1.0.md section 5 table).
const Set<EventType> coreOnlyEvents = <EventType>{
  EventType.sessionStarted,
  EventType.sessionTick,
  EventType.sessionPaused,
  EventType.sessionResumed,
  EventType.sessionEnded,
  EventType.contrastChanged,
  EventType.maskRotated,
  EventType.geometryChanged,
  EventType.stageDropped,
  EventType.engineError,
  EventType.appForegrounded,
  EventType.appBackgrounded,
};

/// Status of one feature after loading.
enum FeatureStatus {
  /// Running.
  enabled,

  /// Not running; see [LoadedFeature.disableReason].
  disabled,
}

/// What the Kernel knows about one feature.
final class LoadedFeature {
  LoadedFeature._(this.feature, this.manifest);

  /// The plug-in.
  final Feature feature;

  /// Its manifest (null if the manifest getter itself threw).
  final FeatureManifest? manifest;

  /// Current status.
  FeatureStatus status = FeatureStatus.enabled;

  /// Why disabled.
  DisableReason? disableReason;

  /// Detail for the log and Parent Settings.
  String? detail;

  int _cancellations = 0;
  int _throws = 0;

  /// Feature id (from the manifest, or the runtime type when it threw).
  String get id => manifest?.id ?? feature.runtimeType.toString();
}

/// The Kernel.
final class Kernel implements EventSink {
  /// Creates a Kernel over an open [database] and [ledger].
  ///
  /// [coreDefaults] are the Core's capability providers (section 6); the app
  /// supplies them because some (content import, the local prescription UI)
  /// live above the Core. [stageController] is the Session Shell's; the
  /// recording default is used until one is installed.
  Kernel({
    required this.database,
    required this.ledger,
    required this.clock,
    this.validator = const PermissiveValidator(),
    Map<Capability, Object> coreDefaults = const <Capability, Object>{},
    StageController? stageController,
    CoreScheduler? scheduler,
    KeyStore? keyStore,
    this.logSink = silentLogSink,
    this.maxHandlerCancellations = 3,
    this.maxHandlerThrows = 20,
    int handlerSlowMs = 50,
    int handlerCancelMs = 500,
  })  : _coreDefaults = Map.unmodifiable(coreDefaults),
        capabilities = CapabilityRegistry(coreDefaults),
        stageController = stageController ?? RecordingStageController(),
        scheduler = scheduler ?? CoreScheduler(RecordingNotificationBackend()),
        keyStore = keyStore ?? InMemoryKeyStore(),
        featureStates = FeatureStateStore(database) {
    bus = EventBus(
        clock: clock,
        onOutcome: _onHandlerOutcome,
        slowMs: handlerSlowMs,
        cancelMs: handlerCancelMs);
  }

  /// Shared database.
  final CoreDatabase database;

  /// The dose ledger; every persisted event goes through it.
  final Ledger ledger;

  /// Clocks.
  final KitClock clock;

  /// Payload and manifest validator.
  final SchemaValidator validator;

  /// Log sink.
  final LogSink logSink;

  /// Cancelled handlers per launch before a feature is disabled.
  final int maxHandlerCancellations;

  /// Throwing handlers per launch before a feature is disabled.
  final int maxHandlerThrows;

  /// Capability registry.
  final CapabilityRegistry capabilities;

  /// Where stage handles route to.
  StageController stageController;

  /// Notifications with quiet hours and caps.
  final CoreScheduler scheduler;

  /// Attention and distance streams from features, routed into the session
  /// the shell attaches; also `context.geometry`.
  final SensorHub sensors = SensorHub();

  /// Every registered content source merged for the picker; the Core's
  /// local-import source is added by the app as `core`.
  final ContentCatalog content = ContentCatalog();

  /// Display modes: `anaglyph` from the Core plus any a feature registered.
  final DisplayModeRegistry displayModes = DisplayModeRegistry();

  /// Platform secure storage behind `context.secrets` (prefixed per
  /// feature). The app passes the same store the ledger uses.
  final KeyStore keyStore;

  final List<void Function(BusEvent event)> _coreListeners =
      <void Function(BusEvent event)>[];

  /// Registers a Core-internal listener called synchronously for every
  /// event right after it is ledgered and before features see it. Core
  /// modules (safety pauses, crash recovery) use this; features use the bus.
  void addCoreListener(void Function(BusEvent event) listener) =>
      _coreListeners.add(listener);

  /// Persisted feature state.
  final FeatureStateStore featureStates;

  /// The bus.
  late final EventBus bus;

  final Map<Capability, Object> _coreDefaults;
  final List<LoadedFeature> _features = <LoadedFeature>[];
  final Semver _kit = Semver.parse(kitVersion);

  /// Features in load order.
  List<LoadedFeature> get features => List.unmodifiable(_features);

  /// The running features.
  Iterable<LoadedFeature> get enabledFeatures =>
      _features.where((f) => f.status == FeatureStatus.enabled);

  /// The record for [id], or null.
  LoadedFeature? featureById(String id) {
    for (final f in _features) {
      if (f.id == id) {
        return f;
      }
    }
    return null;
  }

  KernelLogger get _log => KernelLogger('core', logSink);

  /// Loads [list] following the startup order in the library comment.
  Future<void> loadFeatures(List<Feature> list) async {
    final seen = <String>{};
    for (final feature in list) {
      FeatureManifest? manifest;
      try {
        manifest = feature.manifest;
      } catch (e) {
        final lf = LoadedFeature._(feature, null);
        _features.add(lf);
        _disable(lf, DisableReason.invalidManifest, 'manifest threw: $e');
        continue;
      }
      final lf = LoadedFeature._(feature, manifest);
      _features.add(lf);
      final errors = validator.validateManifest(manifest.toJson());
      if (errors.isNotEmpty) {
        _disable(lf, DisableReason.invalidManifest, errors.join('; '));
        continue;
      }
      if (!seen.add(manifest.id)) {
        _disable(lf, DisableReason.invalidManifest, 'duplicate feature id');
        continue;
      }
      try {
        if (!SemverRange.parse(manifest.kitRange).allows(_kit)) {
          _disable(lf, DisableReason.kitIncompatible,
              'needs ${manifest.kitRange}, running $_kit');
          continue;
        }
      } on FormatException catch (e) {
        _disable(
            lf, DisableReason.invalidManifest, 'bad kitRange: ${e.message}');
        continue;
      }
      final row = featureStates.read(manifest.id);
      if (row != null &&
          !row.enabled &&
          (row.lastError ?? '').startsWith(DisableReason.killSwitch.name)) {
        lf
          ..status = FeatureStatus.disabled
          ..disableReason = DisableReason.killSwitch
          ..detail = 'switched off';
        continue;
      }
    }

    for (final lf in enabledFeatures.toList()) {
      final m = lf.manifest!;
      try {
        final from = database.versionOf(m.storageNamespace);
        await lf.feature.migrate(from == 0 ? null : from,
            NamespacedStore(database, m.storageNamespace));
        database.db.execute(
          'INSERT OR REPLACE INTO core_schema_versions (namespace, version) VALUES (?, ?)',
          [m.storageNamespace, m.schemaVersion],
        );
      } catch (e, st) {
        _disable(lf, DisableReason.migrateFailed, '$e',
            error: e, stackTrace: st);
      }
    }

    for (final lf in enabledFeatures.toList()) {
      final m = lf.manifest!;
      try {
        lf.feature
            .register(_KernelRegistry(this, lf), _KernelContext(this, lf));
      } on UndeclaredExtensionError catch (e, st) {
        _disable(lf, DisableReason.undeclaredExtension, e.what,
            error: e, stackTrace: st);
      } on _DuplicateCapability catch (e) {
        _disable(lf, DisableReason.duplicateCapability, e.message);
      } catch (e, st) {
        _disable(lf, DisableReason.registerFailed, '$e',
            error: e, stackTrace: st);
      }
      if (lf.status == FeatureStatus.enabled) {
        featureStates.write(
          featureId: m.id,
          enabled: true,
          version: m.version,
          lastError: null,
          updatedAt: formatTimestamp(clock.now()),
        );
      }
    }

    // Capability resolution. Disabling a provider can unmet another feature,
    // so iterate until stable.
    var changed = true;
    while (changed) {
      changed = false;
      for (final lf in enabledFeatures.toList()) {
        for (final c in lf.manifest!.capabilitiesRequired) {
          if (!capabilities.has(c)) {
            _disable(lf, DisableReason.unmetCapability, c.name);
            changed = true;
            break;
          }
        }
      }
    }
    _log.info('features loaded', fields: <String, Object?>{
      for (final f in _features)
        f.id: f.status == FeatureStatus.enabled
            ? 'enabled'
            : '${f.disableReason?.name}: ${f.detail}',
    });
  }

  /// Switches a feature off (or back on) for future launches. Off takes
  /// effect now as well.
  void setKillSwitch(String featureId, {required bool enabled}) {
    final lf = featureById(featureId);
    featureStates.setKillSwitch(
      featureId,
      enabled: enabled,
      version: lf?.manifest?.version ?? '0.0.0',
      updatedAt: formatTimestamp(clock.now()),
    );
    if (!enabled && lf != null && lf.status == FeatureStatus.enabled) {
      _disable(lf, DisableReason.killSwitch, 'switched off', persist: false);
    }
  }

  /// Publishes a Core event: validates, ledgers (unless `AttentionSample`)
  /// and fans out. Returns the ledger row (seq -1 when not persisted).
  @override
  LedgerEvent record(EventType type, Map<String, Object?> payload,
      {String? sessionId, String source = 'core'}) {
    final errors = validator.validateEvent(type, payload);
    if (errors.isNotEmpty) throw InvalidEventError(type, errors);
    final LedgerEvent row;
    if (type == EventType.attentionSample) {
      row = LedgerEvent.unpersisted(type, payload,
          sessionId: sessionId,
          source: source,
          tsWall: formatTimestamp(clock.now()),
          tsMono: clock.monotonicMs());
    } else {
      row = ledger.append(type, payload, sessionId: sessionId, source: source);
    }
    final event = BusEvent(type, payload,
        seq: row.seq, source: source, tsWall: row.tsWall, sessionId: sessionId);
    for (final l in List<void Function(BusEvent)>.of(_coreListeners)) {
      l(event);
    }
    bus.publish(event);
    return row;
  }

  /// Disposes every enabled feature, drains the bus and flushes the ledger.
  Future<void> shutdown() async {
    for (final lf in enabledFeatures.toList()) {
      try {
        await lf.feature.dispose();
      } catch (e, st) {
        _log.error('dispose failed for ${lf.id}', error: e, stackTrace: st);
      }
    }
    await bus.drain();
    await sensors.dispose();
    await content.dispose();
    await ledger.flush();
  }

  void _onHandlerOutcome(String featureId, EventType type,
      HandlerOutcome outcome, int elapsedMs, Object? error) {
    final lf = featureById(featureId);
    if (lf == null || lf.status != FeatureStatus.enabled) {
      return;
    }
    final tag = KernelLogger(featureId, logSink);
    switch (outcome) {
      case HandlerOutcome.ok:
        return;
      case HandlerOutcome.slow:
        tag.warn('slow handler', fields: <String, Object?>{
          'event': type.schemaName,
          'ms': elapsedMs
        });
      case HandlerOutcome.cancelled:
        lf._cancellations++;
        tag.warn('handler cancelled', fields: <String, Object?>{
          'event': type.schemaName,
          'ms': elapsedMs,
          'count': lf._cancellations
        });
        if (lf._cancellations >= maxHandlerCancellations) {
          _disable(lf, DisableReason.watchdog,
              '$maxHandlerCancellations handlers over ${bus.cancelMs} ms');
        }
      case HandlerOutcome.threw:
        lf._throws++;
        tag.error('handler threw on ${type.schemaName}', error: error);
        if (lf._throws >= maxHandlerThrows) {
          _disable(lf, DisableReason.handlerFailed,
              '$maxHandlerThrows handlers threw');
        }
    }
  }

  void _disable(LoadedFeature lf, DisableReason reason, String detail,
      {Object? error, StackTrace? stackTrace, bool persist = true}) {
    if (lf.status == FeatureStatus.disabled) {
      return;
    }
    lf
      ..status = FeatureStatus.disabled
      ..disableReason = reason
      ..detail = detail;
    bus.unsubscribeAll(lf.id);
    capabilities.revokeAll(lf.id, _coreDefaults);
    unawaited(scheduler.cancelAll(lf.id));
    unawaited(sensors.removeFeature(lf.id));
    content.removeSource(lf.id);
    displayModes.removeOwner(lf.id);
    _log.warn('feature disabled', fields: <String, Object?>{
      'feature': lf.id,
      'reason': reason.name,
      'detail': detail
    });
    if (error != null) {
      _log.error('cause', error: error, stackTrace: stackTrace);
    }
    if (persist) {
      featureStates.write(
        featureId: lf.id,
        // A launch-time failure is retried next launch: enabled stays true
        // and last_error carries the reason. Only the kill switch persists
        // as disabled.
        enabled: reason != DisableReason.killSwitch,
        version: lf.manifest?.version ?? '0.0.0',
        lastError: '${reason.name}: $detail',
        updatedAt: formatTimestamp(clock.now()),
      );
    }
    unawaited(Future<void>.microtask(() async {
      try {
        await lf.feature.dispose();
      } catch (e, st) {
        _log.error('dispose failed for ${lf.id}', error: e, stackTrace: st);
      }
    }));
  }
}

final class _DuplicateCapability implements Exception {
  _DuplicateCapability(this.message);
  final String message;
}

/// The registry handed to [Feature.register]: checks every use against the
/// manifest before delegating.
final class _KernelRegistry implements FeatureRegistry {
  _KernelRegistry(this.kernel, this.lf);
  final Kernel kernel;
  final LoadedFeature lf;
  FeatureManifest get m => lf.manifest!;

  void _require(ExtensionPoint p, String what) {
    if (!m.extensionPoints.contains(p)) {
      throw UndeclaredExtensionError(m.id, what);
    }
  }

  @override
  void on(EventType type, void Function(KitEvent event) handler) {
    _require(ExtensionPoint.eventSubscribe, 'extensionPoint eventSubscribe');
    if (!m.subscribes.contains(type)) {
      throw UndeclaredExtensionError(m.id, 'subscribe ${type.schemaName}');
    }
    kernel.bus.subscribe(m.id, type, handler);
  }

  /// Like [on] but for asynchronous handlers, so the watchdog can time
  /// their completion. Features reach it by casting; Kit 1.1 will add it to
  /// the interface.
  void onAsync(EventType type, Future<void> Function(KitEvent event) handler) {
    _require(ExtensionPoint.eventSubscribe, 'extensionPoint eventSubscribe');
    if (!m.subscribes.contains(type)) {
      throw UndeclaredExtensionError(m.id, 'subscribe ${type.schemaName}');
    }
    kernel.bus.subscribe(m.id, type, handler);
  }

  @override
  StageHandle stage(StageId id) {
    _require(ExtensionPoint.stageHandle, 'extensionPoint stageHandle');
    if (!m.stages.contains(id)) {
      throw UndeclaredExtensionError(m.id, 'stage ${id.name}');
    }
    return KernelStageHandle(id, kernel.stageController);
  }

  @override
  void provide(Capability capability, Object implementation) {
    _require(
        ExtensionPoint.capabilityProvider, 'extensionPoint capabilityProvider');
    if (!m.capabilitiesProvided.contains(capability)) {
      throw UndeclaredExtensionError(m.id, 'capability ${capability.name}');
    }
    try {
      kernel.capabilities.provide(capability, m.id, implementation);
    } on StateError catch (e) {
      throw _DuplicateCapability(e.message);
    }
  }

  @override
  void provideAttention(Stream<AttentionSampleEvent> samples) {
    _require(ExtensionPoint.dosePolicyHook, 'extensionPoint dosePolicyHook');
    kernel.sensors.addAttention(m.id, samples);
  }

  @override
  void provideDistance(Stream<DistanceSample> samples) {
    _require(
        ExtensionPoint.geometryProvider, 'extensionPoint geometryProvider');
    kernel.sensors.addDistance(m.id, samples);
  }

  @override
  void addContentSource(ContentSource source) {
    _require(ExtensionPoint.contentProvider, 'extensionPoint contentProvider');
    kernel.content.addSource(m.id, source);
  }

  @override
  void addDisplayMode(DisplayModeEncoder encoder) {
    _require(ExtensionPoint.displayMode, 'extensionPoint displayMode');
    kernel.displayModes.add(m.id, encoder);
  }
}

/// The context handed to [Feature.register].
final class _KernelContext implements FeatureContext {
  _KernelContext(this.kernel, this.lf)
      : store = NamespacedStore(kernel.database, lf.manifest!.storageNamespace);
  final Kernel kernel;
  final LoadedFeature lf;

  @override
  final NamespacedStore store;

  @override
  KitLogger get logger => KernelLogger(lf.id, kernel.logSink);

  @override
  KitClock get clock => kernel.clock;

  @override
  KitGeometry get geometry => kernel.sensors;

  @override
  LedgerExport get ledgerExport {
    _requireContext(ExtensionPoint.dataExport, 'extensionPoint dataExport');
    return LedgerExporter(kernel.ledger, PrescriptionStore(kernel.database),
        kernel.clock, lf.id, KernelLogger(lf.id, kernel.logSink));
  }

  @override
  KitSecretStore get secrets {
    _requireContext(ExtensionPoint.dataExport, 'extensionPoint dataExport');
    return FeatureSecretStore(kernel.keyStore, lf.id);
  }

  void _requireContext(ExtensionPoint point, String what) {
    final m = lf.manifest!;
    if (lf.status != FeatureStatus.enabled) {
      throw StateError('${lf.id} is disabled; $what is not available');
    }
    if (!m.extensionPoints.contains(point)) {
      final err = UndeclaredExtensionError(m.id, what);
      kernel._disable(lf, DisableReason.undeclaredExtension, err.what,
          error: err);
      throw err;
    }
  }

  @override
  KitScheduler get scheduler {
    final m = lf.manifest!;
    if (!m.extensionPoints.contains(ExtensionPoint.scheduler)) {
      final err = UndeclaredExtensionError(m.id, 'extensionPoint scheduler');
      kernel._disable(lf, DisableReason.undeclaredExtension, err.what,
          error: err);
      throw err;
    }
    return kernel.scheduler.forFeature(m.id);
  }

  @override
  T? capability<T>(Capability capability) {
    final m = lf.manifest!;
    if (!m.capabilitiesRequired.contains(capability)) {
      final err =
          UndeclaredExtensionError(m.id, 'capability ${capability.name}');
      kernel._disable(lf, DisableReason.undeclaredExtension, err.what,
          error: err);
      throw err;
    }
    return kernel.capabilities.resolve<T>(capability);
  }

  @override
  void publish(KitEvent event) {
    final m = lf.manifest!;
    if (lf.status != FeatureStatus.enabled) {
      throw StateError('${m.id} is disabled');
    }
    if (!m.extensionPoints.contains(ExtensionPoint.eventPublish) ||
        !m.publishes.contains(event.type)) {
      final err =
          UndeclaredExtensionError(m.id, 'publish ${event.type.schemaName}');
      kernel._disable(lf, DisableReason.undeclaredExtension, err.what,
          error: err);
      throw err;
    }
    if (coreOnlyEvents.contains(event.type)) {
      final err = UndeclaredExtensionError(
          m.id, 'core-only event ${event.type.schemaName}');
      kernel._disable(lf, DisableReason.undeclaredExtension, err.what,
          error: err);
      throw err;
    }
    kernel.record(event.type, event.toJson(),
        sessionId: kernel.ledger.openSessionId(), source: m.id);
  }
}
