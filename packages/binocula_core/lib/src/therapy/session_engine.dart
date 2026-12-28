/// The session state machine (design section 5.2): drives the native engine,
/// counts dose, rotates masks, and records every transition in the ledger.
///
/// States: `preparing -> playing <-> paused -> ending -> ended`, plus
/// `interrupted` (background, call, low power, safety pause). The shell
/// calls [tick] once per second while playing; everything else is an
/// explicit transition. The engine never touches pixels: masks are generated
/// here and uploaded through [RenderDriver], and all other rendering is a
/// parameter set ([EngineParams]).
///
/// Dose rules (requirements A1, A2): one `SessionTick` per second of
/// `playing`; `attentive` is null without an attention source (feature F4)
/// and the ledger counts null as attentive; paused and interrupted seconds
/// are never ticks.
library;

import 'dart:typed_data';

import 'package:binocula_kit/binocula_kit.dart';

import '../common/clock.dart';
import '../geometry/geometry_service.dart';
import '../ledger/ledger.dart';
import 'contrast_ramp.dart';
import 'engine_params.dart';
import 'mask_generator.dart';
import 'prescription.dart';

/// What the session engine needs from the native engine. The app adapts
/// `binocula_engine`'s `DichopticEngine` to this; tests use a fake.
abstract interface class RenderDriver {
  /// Uploads an RG8 mask and returns its texture handle.
  Future<int> uploadMask(Uint8List rg8,
      {required int widthPx, required int heightPx});

  /// Replaces the parameter set (cheap, may be called per frame).
  void setParams(Map<String, Object?> paramsJson);

  /// Starts or resumes playback.
  Future<void> play();

  /// Pauses playback.
  Future<void> pause();
}

/// Session lifecycle states (`session.schema.json#/properties/state`).
enum SessionState {
  /// Mask generated, engine configured, not yet playing.
  preparing,

  /// Playing and counting dose.
  playing,

  /// Paused by the child or parent, or by a distance or attention rule.
  paused,

  /// Paused by the system (background, call, low power, safety pause).
  interrupted,

  /// Writing the final events.
  ending,

  /// Done.
  ended,
}

/// Why playback paused (`events.schema.json#/$defs/SessionPaused/cause`).
enum PauseCause {
  /// The child tapped pause.
  child,

  /// The parent paused.
  parent,

  /// The app went to the background or the screen locked.
  background,

  /// An incoming call.
  call,

  /// Low-power mode engaged.
  lowPower,

  /// A safety pause was raised.
  safetyPause,

  /// Viewing distance out of range for 30 seconds.
  distanceOutOfRange,

  /// No face for long enough (feature F4 policy).
  attentionLost,

  /// The engine reported a recoverable error.
  engine,
}

/// Why the block ended (`session.schema.json#/properties/endReason`).
enum EndReason {
  /// Planned minutes reached.
  completed,

  /// The parent stopped it.
  parentStopped,

  /// The child stopped it.
  childStopped,

  /// Interrupted and not resumed within [SessionEngine.resumeWindow].
  interruptedTimeout,

  /// A safety pause ended it.
  safetyPause,

  /// A follow-up visit is overdue.
  followUpOverdue,

  /// The engine failed fatally.
  engineError,

  /// Closed by crash recovery at the next launch.
  crashRecovered,

  /// Distance stayed out of range.
  distanceOutOfRange,
}

/// Everything fixed for one block.
final class SessionConfig {
  /// Creates the configuration.
  const SessionConfig({
    required this.sessionId,
    required this.childId,
    required this.prescription,
    required this.contrastState,
    required this.geometry,
    required this.plannedMinutes,
    required this.amblyopicEye,
    required this.leftFilter,
    required this.rightFilter,
    required this.viewportWidthPx,
    required this.viewportHeightPx,
    required this.targetFps,
    required this.deviceId,
    required this.appVersion,
    this.contentId,
    this.encoder,
    this.calibrationMatrix = AnaglyphParams.identityMatrix,
    this.brightnessFraction,
    this.meanLuminanceWindowFrames = 30,
    this.maskSeed = 0,
    this.displayMode = 'anaglyph',
    this.resumedFromCrash = false,
  });

  /// UUID of this block.
  final String sessionId;

  /// The child.
  final String childId;

  /// The prescription in force.
  final Prescription prescription;

  /// Today's contrast decision.
  final ContrastState contrastState;

  /// Live geometry for this device.
  final GeometryService geometry;

  /// Confirmed block length.
  final int plannedMinutes;

  /// `left` or `right`.
  final String amblyopicEye;

  /// Glasses filter over the left eye (`red`, `cyan`, `blue`).
  final String leftFilter;

  /// Glasses filter over the right eye.
  final String rightFilter;

  /// Therapy viewport width in pixels.
  final int viewportWidthPx;

  /// Therapy viewport height in pixels.
  final int viewportHeightPx;

  /// 30 or 60.
  final int targetFps;

  /// Opaque device identifier.
  final String deviceId;

  /// Core version, recorded in the session row.
  final String appVersion;

  /// Content identifier for the ledger.
  final String? contentId;

  /// Crosstalk compensation from F1.
  final List<double> calibrationMatrix;

  /// Brightness the engine should apply.
  final double? brightnessFraction;

  /// Mean-luma window.
  final int meanLuminanceWindowFrames;

  /// Seed of the per-session random stream (mask seeds and styles). Zero
  /// means "derive from the session id".
  final int maskSeed;

  /// `anaglyph` or `splitStereo`.
  final String displayMode;

  /// Encoder for a feature display mode (from the Kernel's display-mode
  /// registry). Null for `anaglyph`, which the Core builds itself; a
  /// non-anaglyph [displayMode] without one fails at [SessionEngine.start].
  final EncoderParams? encoder;

  /// True when the kernel restarted an interrupted block after a crash.
  final bool resumedFromCrash;
}

/// Per-second engine statistics supplied by the shell from the driver.
final class EngineStatsSample {
  /// Creates a sample.
  const EngineStatsSample(
      {required this.playbackPositionMs,
      this.frameTimeP95Ms,
      this.droppedFrames});

  /// Playback position.
  final int playbackPositionMs;

  /// 95th percentile frame time, if measured.
  final double? frameTimeP95Ms;

  /// Dropped frames in the last second, if measured.
  final int? droppedFrames;
}

/// The engine.
final class SessionEngine {
  /// Creates an engine. [sink] receives every event (the ledger, or the
  /// kernel's bus which forwards to the ledger).
  SessionEngine({
    required this.config,
    required this.driver,
    required this.clock,
    required this.sink,
  }) : _rng = XorShift32(config.maskSeed != 0
            ? config.maskSeed
            : config.sessionId.hashCode & 0xFFFFFFFF);

  /// Block configuration.
  final SessionConfig config;

  /// The native engine adapter.
  final RenderDriver driver;

  /// Clocks.
  final KitClock clock;

  /// Where events go.
  final EventSink sink;

  /// How long an interruption may last before the block ends.
  static const Duration resumeWindow = Duration(minutes: 10);

  final XorShift32 _rng;
  SessionState _state = SessionState.preparing;
  int _tickSeq = 0;
  int _elapsedSeconds = 0;
  int _attentiveSeconds = 0;
  int _pausedMs = 0;
  int _pauseCount = 0;
  int? _pausedAtMono;
  int _secondsSinceRotation = 0;
  int _maskSeed = 0;
  MaskStyle _maskStyle = MaskStyle.blobs;
  int _maskTextureId = 0;
  int? _previousTextureId;
  double _crossFade = 1.0;
  int _playbackPositionMs = 0;
  double? _frameTimeP95Ms;
  int? _droppedFrames;
  EndReason? _endReason;
  String? _startedAt;
  int _startedAtMono = 0;

  // Attention fold since the last tick.
  bool _attentionSeen = false;
  bool _faceSeen = false;
  bool? _gazeOnScreen;
  double? _lastDistanceCm;

  /// Current state.
  SessionState get state => _state;

  /// Seconds of `playing` so far.
  int get elapsedSeconds => _elapsedSeconds;

  /// Seconds counted as attentive.
  int get attentiveSeconds => _attentiveSeconds;

  /// Number of pauses so far.
  int get pauseCount => _pauseCount;

  /// Progress fraction for the child's ring.
  double get progress =>
      (_elapsedSeconds / (config.plannedMinutes * 60)).clamp(0.0, 1.0);

  /// Why the block ended, once it has.
  EndReason? get endReason => _endReason;

  /// The mask seed in force.
  int get maskSeed => _maskSeed;

  /// The mask style in force.
  MaskStyle get maskStyle => _maskStyle;

  /// Generates the first mask, configures the engine, records
  /// `SessionStarted`, and starts playback.
  Future<void> start() async {
    _requireState(SessionState.preparing);
    if (config.displayMode != 'anaglyph' && config.encoder == null) {
      throw StateError(
          'display mode ${config.displayMode} needs an encoder from its feature');
    }
    _startedAt = formatTimestamp(clock.now());
    _startedAtMono = clock.monotonicMs();
    await _rotateMask(initial: true);
    await _pushParams();
    sink.record(EventType.sessionStarted, _startedPayload(),
        sessionId: config.sessionId);
    await driver.play();
    _state = SessionState.playing;
  }

  /// One second of playback. Records a `SessionTick`, advances the mask
  /// rotation and cross-fade, and ends the block when the planned minutes
  /// are reached. Ignored unless playing.
  Future<void> tick(EngineStatsSample stats) async {
    if (_state != SessionState.playing) return;
    _playbackPositionMs = stats.playbackPositionMs;
    _frameTimeP95Ms = stats.frameTimeP95Ms;
    _droppedFrames = stats.droppedFrames;
    final attentive = _foldAttention();
    _elapsedSeconds += 1;
    if (attentive != false) _attentiveSeconds += 1;
    sink.record(
      EventType.sessionTick,
      <String, Object?>{
        'seq': _tickSeq,
        'playbackPositionMs': _playbackPositionMs,
        'contrastPercent': config.contrastState.fellowContrastPercent,
        'maskSeed': _maskSeed,
        'attentive': attentive,
        'facePresent': _attentionSeen ? _faceSeen : null,
        'gazeOnScreen': _gazeOnScreen,
        'distanceCm': _lastDistanceCm,
        'distanceInRange':
            _lastDistanceCm == null ? null : config.geometry.inRange,
        'frameTimeP95Ms': _frameTimeP95Ms,
        'droppedFrames': _droppedFrames,
      },
      sessionId: config.sessionId,
    );
    _tickSeq += 1;
    _resetAttention();

    // Cross-fade progress (per tick; the shell may call advanceCrossFade per frame).
    if (_crossFade < 1.0) {
      final fadeSeconds = config.prescription.maskPolicy.crossFadeSeconds;
      _crossFade = fadeSeconds <= 0
          ? 1.0
          : (_crossFade + 1.0 / fadeSeconds).clamp(0.0, 1.0);
      if (_crossFade >= 1.0) {
        _previousTextureId = null;
      }
      await _pushParams();
    }
    if (_elapsedSeconds >= config.plannedMinutes * 60) {
      await end(EndReason.completed);
      return;
    }
    _secondsSinceRotation += 1;
    if (_secondsSinceRotation >=
        config.prescription.maskPolicy.rotationSeconds) {
      await _rotateMask(initial: false);
      await _pushParams();
    }
  }

  /// Fine-grained cross-fade update between ticks, [fraction] in [0, 1] of
  /// the way through the fade. Cheap; safe to call per frame.
  void advanceCrossFade(double fraction) {
    if (_state != SessionState.playing || _previousTextureId == null) return;
    _crossFade = fraction.clamp(0.0, 1.0);
    driver.setParams(_params().toJson());
  }

  /// Feeds an attention sample from feature F4 (folded into the next tick).
  void attentionSample(
      {required bool facePresent,
      bool? gazeOnScreen,
      double? distanceCm,
      double confidence = 1.0}) {
    _attentionSeen = true;
    _faceSeen = _faceSeen || facePresent;
    if (gazeOnScreen != null) {
      _gazeOnScreen = (_gazeOnScreen ?? false) || gazeOnScreen;
    }
    if (distanceCm != null) {
      _lastDistanceCm = distanceCm;
      final moved = config.geometry
          .addDistanceSample(distanceCm, confidence, clock.monotonicMs());
      if (moved) {
        sink.record(
            EventType.geometryChanged, config.geometry.geometryChangedPayload(),
            sessionId: config.sessionId);
      }
    }
  }

  /// Feeds a measured viewing distance (feature F4's `distance` provider)
  /// without touching attention. Smoothed by the geometry service; publishes
  /// `GeometryChanged` when pixels per degree move by over one percent.
  void distanceSample(double distanceCm, double confidence) {
    _lastDistanceCm = distanceCm;
    final moved = config.geometry
        .addDistanceSample(distanceCm, confidence, clock.monotonicMs());
    if (moved) {
      sink.record(
          EventType.geometryChanged, config.geometry.geometryChangedPayload(),
          sessionId: config.sessionId);
    }
  }

  /// Applies the distance watchdog: pauses the block if the child has been
  /// out of range for 30 seconds. Call once per second from the shell.
  Future<void> checkDistance() async {
    if (_state != SessionState.playing) return;
    if (config.geometry.advice(clock.monotonicMs()) == DistanceAdvice.pause) {
      await pause(PauseCause.distanceOutOfRange);
    }
  }

  /// Pauses playback. From `playing` only; `background`, `call`, `lowPower`
  /// and `safetyPause` causes enter `interrupted`, the rest `paused`.
  Future<void> pause(PauseCause cause) async {
    _requireState(SessionState.playing);
    await driver.pause();
    _pausedAtMono = clock.monotonicMs();
    _pauseCount += 1;
    _state = switch (cause) {
      PauseCause.background ||
      PauseCause.call ||
      PauseCause.lowPower ||
      PauseCause.safetyPause =>
        SessionState.interrupted,
      _ => SessionState.paused,
    };
    sink.record(
      EventType.sessionPaused,
      <String, Object?>{
        'cause': cause.name,
        'playbackPositionMs': _playbackPositionMs
      },
      sessionId: config.sessionId,
    );
  }

  /// Resumes playback from `paused` or `interrupted`. An interruption older
  /// than [resumeWindow] ends the block with `interruptedTimeout` instead.
  Future<void> resume() async {
    if (_state != SessionState.paused && _state != SessionState.interrupted) {
      throw StateError('cannot resume from $_state');
    }
    final pausedFor = clock.monotonicMs() - _pausedAtMono!;
    if (_state == SessionState.interrupted &&
        pausedFor > resumeWindow.inMilliseconds) {
      await end(EndReason.interruptedTimeout);
      return;
    }
    _pausedMs += pausedFor;
    _pausedAtMono = null;
    sink.record(
      EventType.sessionResumed,
      <String, Object?>{
        'pausedForMs': pausedFor,
        'playbackPositionMs': _playbackPositionMs
      },
      sessionId: config.sessionId,
    );
    await driver.play();
    _state = SessionState.playing;
  }

  /// Ends the block. Allowed from any state but `ended`; a pause in progress
  /// is not counted as paused time.
  Future<void> end(EndReason reason) async {
    if (_state == SessionState.ended) return;
    if (_state == SessionState.playing) await driver.pause();
    _state = SessionState.ending;
    _endReason = reason;
    sink.record(
      EventType.sessionEnded,
      <String, Object?>{
        'endReason': reason.name,
        'elapsedSeconds': _elapsedSeconds,
        'attentiveSeconds': _attentiveSeconds,
        'pausedSeconds': _pausedMs ~/ 1000,
        'pauseCount': _pauseCount,
        'contrastMinPercent': config.contrastState.fellowContrastPercent,
        'contrastMaxPercent': config.contrastState.fellowContrastPercent,
      },
      sessionId: config.sessionId,
    );
    _state = SessionState.ended;
  }

  /// The session row (`session.schema.json`) at the current state.
  Map<String, Object?> sessionJson() => <String, Object?>{
        'id': config.sessionId,
        'childId': config.childId,
        'prescriptionId': config.prescription.id,
        'deviceId': config.deviceId,
        if (config.contentId != null) 'contentId': config.contentId,
        'displayMode': config.displayMode,
        'plannedMinutes': config.plannedMinutes,
        'fellowContrastPercent': config.contrastState.fellowContrastPercent,
        'startedAt': _startedAt ?? formatTimestamp(clock.now()),
        'startedAtMono': _startedAtMono,
        if (_state == SessionState.ended)
          'endedAt': formatTimestamp(clock.now()),
        'state': _state.name,
        if (_endReason != null) 'endReason': _endReason!.name,
        'appVersion': config.appVersion,
        'geometryVersion': config.geometry.geometry.version,
      };

  /// The parameter set currently in force.
  EngineParams currentParams() => _params();

  Map<String, Object?> _startedPayload() => <String, Object?>{
        'childId': config.childId,
        'prescriptionId': config.prescription.id,
        'deviceId': config.deviceId,
        if (config.contentId != null) 'contentId': config.contentId,
        'displayMode': config.displayMode,
        'plannedMinutes': config.plannedMinutes,
        'fellowContrastPercent': config.contrastState.fellowContrastPercent,
        'pxPerDeg': _round(config.geometry.pxPerDeg, 2),
        'distanceCm': _round(config.geometry.distanceCm, 1),
        'distanceSource': config.geometry.source.name,
        'resumedFromCrash': config.resumedFromCrash,
      };

  bool? _foldAttention() {
    if (!_attentionSeen) return null;
    if (!_faceSeen) return false;
    final gaze = _gazeOnScreen;
    return gaze ?? true;
  }

  void _resetAttention() {
    _attentionSeen = false;
    _faceSeen = false;
    _gazeOnScreen = null;
  }

  Future<void> _rotateMask({required bool initial}) async {
    final policy = config.prescription.maskPolicy;
    final styles = policy.styles.map(MaskStyle.values.byName).toList();
    final fromSeed = _maskSeed;
    final style = pickStyle(_rng, styles);
    final seed = _rng.next();
    final px = config.geometry.renderPx;
    final mask = generateMask(
      MaskParams(
          style: style,
          featurePx: px.maskFeaturePx,
          softPx: px.maskSoftEdgePx,
          coverage: policy.coverageFraction,
          seed: seed),
      config.viewportWidthPx,
      config.viewportHeightPx,
    );
    final textureId = await driver.uploadMask(mask.toRg8(),
        widthPx: config.viewportWidthPx, heightPx: config.viewportHeightPx);
    if (initial) {
      _previousTextureId = null;
      _crossFade = 1.0;
    } else {
      _previousTextureId = _maskTextureId;
      _crossFade = policy.crossFadeSeconds <= 0 ? 1.0 : 0.0;
      if (_crossFade >= 1.0) {
        _previousTextureId = null;
      }
      sink.record(
        EventType.maskRotated,
        <String, Object?>{
          'fromSeed': fromSeed,
          'toSeed': seed,
          'style': style.name
        },
        sessionId: config.sessionId,
      );
    }
    _maskTextureId = textureId;
    _maskSeed = seed;
    _maskStyle = style;
    _secondsSinceRotation = 0;
  }

  Future<void> _pushParams() async => driver.setParams(_params().toJson());

  EngineParams _params() {
    final px = config.geometry.renderPx;
    final blurPolicy = config.prescription.fixationBlur;
    return EngineParams(
      amblyopicEye: config.amblyopicEye,
      fellowContrastPercent: config.contrastState.fellowContrastPercent,
      meanLuminanceWindowFrames: config.meanLuminanceWindowFrames,
      maskTextureId: _maskTextureId,
      previousMaskTextureId: _previousTextureId,
      maskWidthPx: config.viewportWidthPx,
      maskHeightPx: config.viewportHeightPx,
      crossFade: _crossFade,
      encoder: config.encoder ??
          AnaglyphParams(
            amblyopicChannel: amblyopicChannelFor(
              amblyopicEye: config.amblyopicEye,
              leftFilter: config.leftFilter,
              rightFilter: config.rightFilter,
            ),
            calibrationMatrix: config.calibrationMatrix,
          ),
      targetFps: config.targetFps,
      blur: blurPolicy == null
          ? null
          : BlurStageParams(
              enabled: false, // enabled by feature F4 through its stage handle
              centerX: 0.5,
              centerY: 0.5,
              radiusPx: px.blurRadiusPx,
              sigmaPx: px.blurSigmaPx,
              featherPx: px.blurFeatherPx,
            ),
      brightnessFraction: config.brightnessFraction,
    );
  }

  void _requireState(SessionState expected) {
    if (_state != expected) {
      throw StateError('expected $expected but was $_state');
    }
  }

  static double _round(double x, int decimals) {
    var f = 1.0;
    for (var i = 0; i < decimals; i++) {
      f *= 10;
    }
    return (x * f).roundToDouble() / f;
  }
}
