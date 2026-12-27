/// Calibration (f1_calibration): display and distance calibration for
/// anaglyph therapy (design section 6, F1).
///
/// The parent chooses the glasses, measures how much light leaks through
/// each filter by tapping the faintest visible test patches, confirms the
/// physical screen size with a bank card, and sets the brightness. The
/// feature derives the 3x3 crosstalk-compensation matrix the encoder
/// multiplies every frame by, stores the record per device and glasses,
/// provides it through the `calibrationMatrix` capability and publishes
/// `CalibrationUpdated` so the ledger records when it changed.
///
/// Layout:
/// - `src/glasses.dart`: the glasses catalogue.
/// - `src/crosstalk.dart`: leak model and compensation matrix.
/// - `src/screen_check.dart`: bank-card screen-size check.
/// - `src/calibration_flow.dart`: the step-by-step parent flow.
/// - `src/calibration_store.dart`: persistence in the feature namespace.
/// - `src/provider.dart`: the capability provider.
///
/// The Flutter screens (Parent Settings card and the `uiFlow` wizard) call
/// [startCalibration], drive the [CalibrationFlow] and call [complete].
/// They live in the app and are not part of this pure-Dart package.
library;

import 'package:binocula_kit/binocula_kit.dart';

import 'src/calibration_flow.dart';
import 'src/calibration_store.dart';
import 'src/provider.dart';

export 'src/calibration_flow.dart';
export 'src/calibration_store.dart';
export 'src/crosstalk.dart';
export 'src/glasses.dart';
export 'src/provider.dart';
export 'src/screen_check.dart';

/// Storage schema version of this feature: 1 = key-value records
/// (`calibration:*`, `current:*`).
const int f1SchemaVersion = 1;

/// Entry point of the Calibration feature.
final class F1CalibrationFeature implements Feature {
  /// Creates the feature for [deviceId] (the Core's opaque device
  /// identifier, known to the app's composition root). Does no work.
  F1CalibrationFeature({this.deviceId = 'unknown-device'});

  /// The device whose calibration this instance manages.
  final String deviceId;

  CalibrationStore? _store;
  CalibrationProvider? _provider;
  FeatureContext? _context;

  /// The capability provider once registered; null before.
  CalibrationProvider? get provider => _provider;

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f1_calibration',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Calibration',
        description:
            'Guides the parent through glasses, anaglyph crosstalk and physical screen-size calibration so therapy geometry and colour separation are correct on this device.',
        extensionPoints: {
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.eventPublish
        },
        publishes: {EventType.calibrationUpdated},
        subscribes: const <EventType>{},
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.calibrationMatrix},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: false,
        childFacing: false,
        schemaVersion: f1SchemaVersion,
      );

  /// Version 1 is key-value only, so there is nothing to create; a later
  /// version that changes the record shape rewrites `calibration:*` here,
  /// guarded by [from], and stays idempotent.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {
    _store = CalibrationStore(store);
  }

  /// Loads the current record for [deviceId] (defaults when none) and
  /// provides the `calibrationMatrix` capability. The load is asynchronous;
  /// the provider starts at defaults and updates when the read completes,
  /// which is before any session can start.
  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _context = context;
    _store ??= CalibrationStore(context.store);
    final provider = CalibrationProvider(DisplayCalibration.defaults(deviceId));
    _provider = provider;
    registry.provide(Capability.calibrationMatrix, provider);
    _store!.loadCurrent(deviceId).then((stored) {
      if (stored != null) provider.update(stored);
    });
  }

  /// Waits for the stored record to be applied to the provider. The app
  /// awaits this before the first session; tests use it for determinism.
  Future<void> ready() => _store!.loadCurrent(deviceId).then((stored) {
        if (stored != null && !identical(stored, _provider!.calibration)) {
          _provider!.update(stored);
        }
      });

  /// Starts a new flow. [platformPxPerCm], [defaultBrightnessFraction] and
  /// [targetDistanceCm] come from the Core's device geometry via the app.
  CalibrationFlow startCalibration({
    required double platformPxPerCm,
    required double defaultBrightnessFraction,
    required double targetDistanceCm,
  }) {
    final context = _context;
    if (context == null) throw StateError('feature not registered');
    return CalibrationFlow(
      CalibrationInputs(
        deviceId: deviceId,
        platformPxPerCm: platformPxPerCm,
        defaultBrightnessFraction: defaultBrightnessFraction,
        targetDistanceCm: targetDistanceCm,
      ),
      now: () => _timestamp(context.clock.now()),
    );
  }

  /// Stores the finished flow's record, updates the provider and publishes
  /// `CalibrationUpdated`. Throws [StateError] if the flow is not done.
  Future<DisplayCalibration> complete(CalibrationFlow flow) async {
    final result = flow.result;
    if (result == null) throw StateError('flow not finished: ${flow.step}');
    final context = _context;
    if (context == null) throw StateError('feature not registered');
    await _store!.save(result);
    _provider!.update(result);
    context.publish(CalibrationUpdatedEvent(
      deviceId: result.deviceId,
      glassesModel: result.glassesModel,
      crosstalkMatrix: result.crosstalkMatrix,
      measuredCrosstalk: result.measuredCrosstalk,
      brightnessFraction: result.brightnessFraction,
      screenSizeConfirmed: result.screenSizeConfirmed,
    ));
    context.logger.info('calibration saved', fields: <String, Object?>{
      'glasses': result.glassesModel,
      'measuredCrosstalk': result.measuredCrosstalk,
      'measuredPxPerCm': result.measuredPxPerCm,
    });
    return result;
  }

  /// Switches to a previously calibrated pair of glasses. Returns false if
  /// that pair was never calibrated on this device.
  Future<bool> useGlasses(String glassesId) async {
    if (!await _store!.setCurrent(deviceId, glassesId)) return false;
    _provider!.update((await _store!.load(deviceId, glassesId))!);
    return true;
  }

  @override
  Future<void> dispose() async {
    await _provider?.dispose();
    _provider = null;
    _context = null;
  }

  /// ISO 8601 with milliseconds; UTC gets `Z`, otherwise the offset. The
  /// same shape as the Core's `formatTimestamp`, repeated here because a
  /// feature cannot import the Core.
  static String _timestamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    final base = '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-'
        '${two(t.day)}T${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}';
    if (t.isUtc) return '${base}Z';
    final o = t.timeZoneOffset;
    final sign = o.isNegative ? '-' : '+';
    return '$base$sign${two(o.inHours.abs())}:${two(o.inMinutes.abs() % 60)}';
  }
}
