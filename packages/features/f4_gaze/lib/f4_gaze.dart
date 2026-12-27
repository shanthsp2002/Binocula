/// Gaze and Presence (f4_gaze): the front camera as an attention sensor
/// (design section 6, F4; requirements A2, D5, D4 geometry).
///
/// What it does, per session:
/// 1. The app starts the camera pipeline ([FaceSource]) and calls
///    [F4GazeFeature.beginSession] with the child's age and the viewport.
/// 2. Distance first ([DistanceEstimator]): every observation with pupil
///    spacing becomes a [DistanceSample] on the `distance` capability and
///    the geometry provider hook, so the Core corrects pixels per degree
///    live and nudges the child back to the target distance.
/// 3. Optionally a 20-second butterfly calibration ([GazeCalibration]); on
///    success the session has a gaze model, otherwise presence only.
/// 4. Observations go through the [AttentionPolicy]: a full-rate stream of
///    `AttentionSampleEvent` into the dose hook, a 1 Hz summary onto the
///    bus, gaze samples on the `gaze` capability, and trusted gaze into the
///    fixation blur through the [BlurDriver].
/// 5. [endSession] stops the blur and the camera.
///
/// Nothing here holds an image. The platform detector hands over numbers
/// (`src/camera.dart`) and the feature stores only the last gaze model's
/// accuracy for the Parent Settings readout.
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

import 'src/attention.dart';
import 'src/blur_driver.dart';
import 'src/camera.dart';
import 'src/distance.dart';
import 'src/gaze.dart';

export 'src/attention.dart';
export 'src/blur_driver.dart';
export 'src/camera.dart';
export 'src/distance.dart';
export 'src/gaze.dart';

/// Storage schema version: 1 = `lastAccuracyDeg`, `sessionsCalibrated`
/// key-value records.
const int f4SchemaVersion = 1;

/// Milliseconds between bus summaries.
const int summaryIntervalMs = 1000;

/// What the app needs to begin a session.
final class GazeSessionConfig {
  /// Creates the configuration.
  const GazeSessionConfig(
      {required this.childAgeYears,
      required this.viewportWidthPx,
      required this.viewportHeightPx,
      this.blurSpec = const BlurSpec()});

  /// For the interpupillary table.
  final int childAgeYears;

  /// Therapy viewport width in pixels.
  final double viewportWidthPx;

  /// Therapy viewport height in pixels.
  final double viewportHeightPx;

  /// Blur sizes in degrees.
  final BlurSpec blurSpec;
}

/// Entry point of the Gaze and Presence feature. Implements the three
/// capabilities it provides.
final class F4GazeFeature
    implements Feature, PresenceProvider, GazeProvider, DistanceProvider {
  /// Creates the feature over [source]. Does no work.
  F4GazeFeature({required FaceSource source}) : _source = source;

  final FaceSource _source;
  FeatureContext? _context;
  FeatureRegistry? _registry;
  final StreamController<AttentionSampleEvent> _attention =
      StreamController<AttentionSampleEvent>.broadcast();
  final StreamController<DistanceSample> _distance =
      StreamController<DistanceSample>.broadcast();
  final StreamController<GazeSample> _gaze =
      StreamController<GazeSample>.broadcast();
  final StreamController<bool> _presence = StreamController<bool>.broadcast();
  _Live? _live;
  double? _accuracyDeg;

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f4_gaze',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Gaze and Presence',
        description:
            'Uses the front camera to detect presence, estimate viewing distance and track gaze, feeding attention into dose and driving the fixation blur stage.',
        extensionPoints: {
          ExtensionPoint.dosePolicyHook,
          ExtensionPoint.geometryProvider,
          ExtensionPoint.stageHandle,
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.eventPublish,
          ExtensionPoint.uiFlow
        },
        publishes: {EventType.attentionSample},
        subscribes: const <EventType>{},
        stages: {StageId.fixationBlur},
        capabilitiesProvided: {
          Capability.presence,
          Capability.gaze,
          Capability.distance
        },
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: true,
        storesPersonalData: false,
        childFacing: false,
        schemaVersion: f4SchemaVersion,
      );

  /// Version 1 is key-value only; nothing to create.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _context = context;
    _registry = registry;
    registry.provide(Capability.presence, this);
    registry.provide(Capability.gaze, this);
    registry.provide(Capability.distance, this);
    registry.provideAttention(_attention.stream);
    registry.provideDistance(_distance.stream);
    unawaited(context.store
        .get('lastAccuracyDeg')
        .then((v) => _accuracyDeg = v == null ? null : double.tryParse(v)));
  }

  @override
  Stream<bool> get facePresent => _presence.stream;

  @override
  Stream<GazeSample> get gazeSamples => _gaze.stream;

  @override
  double? get accuracyDeg => _live?.policy.model?.rmsErrorDeg ?? _accuracyDeg;

  @override
  Stream<DistanceSample> get distanceSamples => _distance.stream;

  /// Attention mode of the running session, or null between sessions.
  AttentionMode? get mode => _live?.policy.mode;

  /// Opens the camera and starts distance and presence for a session.
  /// Returns once the camera runs.
  Future<void> beginSession(GazeSessionConfig config) async {
    await endSession();
    await _source.start();
    final estimator = DistanceEstimator(
        ipdCm: ipdCmForAge(config.childAgeYears),
        intrinsics: _source.intrinsics);
    final live = _Live(
      config: config,
      estimator: estimator,
      policy: AttentionPolicy(),
      blur: BlurDriver(
          _registry!.stage(StageId.fixationBlur), _context!.geometry,
          spec: config.blurSpec),
    );
    _live = live;
    live.subscription =
        _source.observations.listen((o) => _onObservation(live, o));
  }

  /// Runs the butterfly calibration on the live session: feeds observations
  /// to the calibration while [butterflyPosition] says where the butterfly
  /// is, until [durationMs] of observations have passed. Returns the
  /// accuracy in degrees, or null when the fit was rejected (presence-only
  /// session). The app animates the butterfly with the same [butterflyAt].
  Future<double?> calibrate(
      {({double x, double y}) Function(double seconds) butterflyPosition =
          butterflyAt,
      double durationMs = calibrationSeconds * 1000}) async {
    final live = _live;
    if (live == null) {
      throw StateError('no session');
    }
    final ppd = _context!.geometry.pxPerDeg;
    if (ppd == null) {
      throw StateError('no session geometry');
    }
    final cal = GazeCalibration(
        viewportWidthPx: live.config.viewportWidthPx,
        viewportHeightPx: live.config.viewportHeightPx,
        pxPerDeg: ppd);
    live.calibration = cal;
    live.calibrationStartMs = null;
    live.calibrationDurationMs = durationMs;
    live.butterfly = butterflyPosition;
    await live.calibrationDone.future;
    live.calibration = null;
    final model = cal.fit();
    final accepted =
        model != null && model.rmsErrorDeg <= maxAcceptableErrorDeg;
    live.policy.model = accepted ? model : null;
    final acc = accepted ? model.rmsErrorDeg : null;
    _accuracyDeg = acc;
    final store = _context!.store;
    if (acc != null) {
      await store.set('lastAccuracyDeg', acc.toString());
      final n = int.tryParse(await store.get('sessionsCalibrated') ?? '') ?? 0;
      await store.set('sessionsCalibrated', (n + 1).toString());
    }
    _context!.logger.info('gaze calibration', fields: <String, Object?>{
      'pairs': cal.pairs,
      'accuracyDeg': acc,
      'accepted': accepted
    });
    return acc;
  }

  /// Stops the blur and the camera. A calibration still running is
  /// finished with the pairs it has.
  Future<void> endSession() async {
    final live = _live;
    if (live == null) {
      return;
    }
    _live = null;
    if (!live.calibrationDone.isCompleted) live.calibrationDone.complete();
    await live.subscription?.cancel();
    live.blur.stop();
    await _source.stop();
    if (live.lastPresent == true) {
      _presence.add(false);
    }
  }

  void _onObservation(_Live live, FaceObservation o) {
    if (live.lastPresent != o.facePresent) {
      live.lastPresent = o.facePresent;
      _presence.add(o.facePresent);
    }
    final cal = live.calibration;
    if (cal != null) {
      live.calibrationStartMs ??= o.tMonoMs;
      final t = (o.tMonoMs - live.calibrationStartMs!) / 1000.0;
      if (o.tMonoMs - live.calibrationStartMs! >= live.calibrationDurationMs) {
        if (!live.calibrationDone.isCompleted) {
          live.calibrationDone.complete();
        }
      } else {
        cal.add(o, live.butterfly!(t));
      }
    }
    final cm = live.estimator.estimate(o);
    if (cm != null) {
      _distance.add(DistanceSample(
          distanceCm: cm, confidence: o.confidence, tMonoMs: o.tMonoMs));
    }
    final result = live.policy.apply(o, cm);
    _attention.add(result.attention);
    live.samples++;
    final g = result.gaze;
    if (g != null) {
      _gaze.add(g);
      if (g.onScreen) {
        live.blur.follow(g);
      } else {
        live.blur.stop();
      }
    } else {
      live.blur.stop();
    }
    if (live.lastSummaryMs == null ||
        o.tMonoMs - live.lastSummaryMs! >= summaryIntervalMs) {
      live.lastSummaryMs = o.tMonoMs;
      _context!.publish(result.attention);
    }
  }

  /// Observations processed in the running session (for budget checks).
  int get samplesThisSession => _live?.samples ?? 0;

  @override
  Future<void> dispose() async {
    await endSession();
    await _attention.close();
    await _distance.close();
    await _gaze.close();
    await _presence.close();
    _context = null;
  }
}

final class _Live {
  _Live(
      {required this.config,
      required this.estimator,
      required this.policy,
      required this.blur});
  final GazeSessionConfig config;
  final DistanceEstimator estimator;
  final AttentionPolicy policy;
  final BlurDriver blur;
  // Cancelled in F4GazeFeature.endSession.
  // ignore: cancel_subscriptions
  StreamSubscription<FaceObservation>? subscription;
  GazeCalibration? calibration;
  int? calibrationStartMs;
  double calibrationDurationMs = 0;
  ({double x, double y}) Function(double seconds)? butterfly;
  Completer<void> calibrationDone = Completer<void>();
  bool? lastPresent;
  int? lastSummaryMs;
  int samples = 0;
}
