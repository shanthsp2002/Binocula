/// Running one therapy block (app-shell-plan.md, workstream C): the Core's
/// `SessionEngine` driven by the engine port, with the Kernel's sensors and
/// stages attached, interruptions handled as design 5.10 says, and every
/// outcome ledgered by the Core. The screens observe [BlockHandle] and call
/// its methods; they never touch the engine.
library;

import 'dart:async';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';

import 'bootstrap.dart';
import 'day_planner.dart';
import 'engine_driver.dart';
import 'ports.dart';

/// How long a backgrounded block waits before it is closed (design 5.10).
const Duration defaultResumeWindow = Duration(minutes: 10);

/// Where a block stands.
enum BlockPhase {
  /// Loading content and the first mask.
  starting,

  /// Counting dose.
  playing,

  /// Paused, by whom [BlockHandle.pauseCause] says.
  paused,

  /// Content finished before the block did; the shell offers the next.
  needsContent,

  /// Over, with [BlockHandle.endReason].
  ended,
}

/// How to start a block.
final class BlockRequest {
  /// Creates a request.
  const BlockRequest({
    required this.plan,
    required this.content,
    required this.viewportWidthPx,
    required this.viewportHeightPx,
    this.contentId,
    this.encoder,
    this.displayMode = 'anaglyph',
    this.inViewerDistanceCm,
    this.calibrationMatrix = AnaglyphParams.identityMatrix,
    this.brightnessFraction,
    this.leftFilter = 'red',
    this.rightFilter = 'cyan',
    this.plannedMinutes,
  });

  /// Today's plan; must allow a start.
  final DayPlan plan;

  /// What to play.
  final ContentRef content;

  /// Viewport in physical pixels.
  final int viewportWidthPx;

  /// Viewport in physical pixels.
  final int viewportHeightPx;

  /// Catalogue id of the content, for the session record.
  final String? contentId;

  /// A feature's encoder (F8), or null for the Core anaglyph.
  final EncoderParams? encoder;

  /// Display mode name matching [encoder].
  final String displayMode;

  /// In a viewer, the eye-to-screen distance (F8); flat screen when null.
  final double? inViewerDistanceCm;

  /// F1's crosstalk compensation, identity by default.
  final List<double> calibrationMatrix;

  /// Brightness the shell set, as a fraction of the device's maximum.
  final double? brightnessFraction;

  /// Glasses filter on the left eye.
  final String leftFilter;

  /// Glasses filter on the right eye.
  final String rightFilter;

  /// Override of the plan's block length (shorter only).
  final int? plannedMinutes;
}

/// A running block.
final class BlockHandle {
  BlockHandle._(this._coordinator, this.engine, this.driver, this.port,
      this.geometry, this.sessionId);

  final SessionCoordinator _coordinator;

  /// The Core session.
  final SessionEngine engine;

  /// The engine adapter.
  final EngineRenderDriver driver;

  /// The engine.
  final EnginePort port;

  /// Live geometry for this block.
  final GeometryService geometry;

  /// The session id in the ledger.
  final String sessionId;

  // ignore: close_sinks, closed with the phases when the block ends
  final StreamController<void> _ticks = StreamController<void>.broadcast();

  final StreamController<BlockPhase> _phases =
      StreamController<BlockPhase>.broadcast();
  BlockPhase _phase = BlockPhase.starting;
  PauseCause? _pauseCause;
  int? _backgroundedAtMono;
  bool _inCall = false;

  /// Current phase.
  BlockPhase get phase => _phase;

  /// Phase changes.
  Stream<BlockPhase> get phases => _phases.stream;

  /// Fires once per engine statistics sample while playing, after the
  /// Core has ticked: the moment [progress] and [elapsedSeconds] change.
  Stream<void> get ticks => _ticks.stream;

  /// Why paused, while [phase] is paused.
  PauseCause? get pauseCause => _pauseCause;

  /// Why ended, once [phase] is ended.
  EndReason? get endReason => engine.endReason;

  /// Dose progress in `[0, 1]`.
  double get progress => engine.progress;

  /// Seconds counted so far.
  int get elapsedSeconds => engine.elapsedSeconds;

  /// The child or parent pauses; always allowed (design 8.4).
  Future<void> pauseByChild() => _pause(PauseCause.child);

  /// The parent pauses.
  Future<void> pauseByParent() => _pause(PauseCause.parent);

  /// Resumes after any pause the shell may clear itself.
  Future<void> resume() async {
    if (_phase != BlockPhase.paused || _inCall) return;
    await engine.resume();
    _pauseCause = null;
    _backgroundedAtMono = null;
    _set(BlockPhase.playing);
  }

  /// The child or parent stops the block.
  Future<void> stop({bool byParent = false}) =>
      _end(byParent ? EndReason.parentStopped : EndReason.childStopped);

  /// Plays [content] after the previous content ended.
  Future<void> continueWith(ContentRef content) async {
    if (_phase != BlockPhase.needsContent) return;
    await port.load(content);
    await engine.resume();
    _pauseCause = null;
    _set(BlockPhase.playing);
  }

  /// An app lifecycle change (design 5.10): background pauses and starts
  /// the resume window; foreground within it resumes, after it closes the
  /// block; a call pauses and holds the block until it ends.
  Future<void> lifecycle(LifecycleEvent event) async {
    final mono = _coordinator.runtime.config.clock.monotonicMs();
    switch (event) {
      case LifecycleEvent.background:
        if (_phase == BlockPhase.playing) {
          _backgroundedAtMono = mono;
          await _pause(PauseCause.background);
        }
        _coordinator.runtime.kernel.record(
            EventType.appBackgrounded, const <String, Object?>{},
            sessionId: sessionId);
      case LifecycleEvent.foreground:
        _coordinator.runtime.kernel.record(
            EventType.appForegrounded, const <String, Object?>{},
            sessionId: sessionId);
        final since = _backgroundedAtMono;
        if (since == null || _phase != BlockPhase.paused) return;
        if (mono - since > _coordinator.resumeWindow.inMilliseconds) {
          await _end(EndReason.interruptedTimeout);
        } else if (!_inCall) {
          await resume();
        }
      case LifecycleEvent.callStarted:
        _inCall = true;
        if (_phase == BlockPhase.playing) {
          _backgroundedAtMono = mono;
          await _pause(PauseCause.call);
        }
      case LifecycleEvent.callEnded:
        _inCall = false;
        final since = _backgroundedAtMono;
        if (_phase != BlockPhase.paused || since == null) return;
        if (mono - since > _coordinator.resumeWindow.inMilliseconds) {
          await _end(EndReason.interruptedTimeout);
        } else {
          await resume();
        }
    }
  }

  Future<void> _pause(PauseCause cause) async {
    if (_phase != BlockPhase.playing) return;
    await engine.pause(cause);
    _pauseCause = cause;
    _set(BlockPhase.paused);
  }

  Future<void> _end(EndReason reason) async {
    if (_phase == BlockPhase.ended) return;
    if (engine.state != SessionState.ended) await engine.end(reason);
    _set(BlockPhase.ended);
    await _coordinator._release(this);
    await _phases.close();
    await _ticks.close();
  }

  void _set(BlockPhase p) {
    _phase = p;
    if (!_phases.isClosed) _phases.add(p);
  }

  Future<void> _onStats(EngineStatsSample s) async {
    if (_phase != BlockPhase.playing) return;
    await engine.tick(s);
    if (!_ticks.isClosed) _ticks.add(null);
    if (engine.state == SessionState.ended) {
      _set(BlockPhase.ended);
      await _coordinator._release(this);
      await _phases.close();
      await _ticks.close();
      return;
    }
    await engine.checkDistance();
    if (engine.state == SessionState.paused) {
      _pauseCause = PauseCause.distanceOutOfRange;
      _set(BlockPhase.paused);
    } else if (engine.state == SessionState.ended) {
      _set(BlockPhase.ended);
      await _coordinator._release(this);
      await _phases.close();
      await _ticks.close();
    }
  }

  void _onStageDropped(StageId id, double measuredMs, double budgetMs) {
    _coordinator.runtime.kernel.record(
      EventType.stageDropped,
      <String, Object?>{
        'stageId': id.name,
        'reason': 'overBudget',
        'measuredMs': measuredMs,
        'budgetMs': budgetMs,
      },
      sessionId: sessionId,
    );
  }

  Future<void> _onFailure(EngineFailureReport f) async {
    _coordinator.runtime.kernel.record(
      EventType.engineError,
      <String, Object?>{'code': f.code, 'message': f.message, 'fatal': f.fatal},
      sessionId: sessionId,
    );
    if (f.fatal) await _end(EndReason.engineError);
  }

  Future<void> _onEnded() async {
    if (_phase != BlockPhase.playing) return;
    await engine.pause(PauseCause.engine);
    _pauseCause = PauseCause.engine;
    _set(BlockPhase.needsContent);
  }
}

/// Starts blocks for the bound child.
final class SessionCoordinator {
  /// Creates a coordinator; [engineFactory] makes one engine per block.
  SessionCoordinator(
    this.runtime, {
    required this.engineFactory,
    required this.newId,
    this.resumeWindow = defaultResumeWindow,
  });

  /// The booted Core.
  final AppRuntime runtime;

  /// Makes engines.
  final EngineFactory engineFactory;

  /// UUID source for session ids.
  final String Function() newId;

  /// How long a backgrounded block waits.
  final Duration resumeWindow;

  BlockHandle? _current;

  /// The block in progress, or null.
  BlockHandle? get current => _current;

  /// Starts a block, or throws [StateError] when the plan forbids one or a
  /// block is already running. The returned handle is playing.
  Future<BlockHandle> start(BlockRequest request) async {
    final child = runtime.child;
    if (child == null) throw StateError('bind a child first');
    if (_current != null) throw StateError('a block is already running');
    final plan = request.plan;
    if (!plan.canStart) throw StateError('the plan does not allow a block');
    final minutes = request.plannedMinutes == null
        ? plan.nextBlockMinutes!
        : request.plannedMinutes!.clamp(1, plan.nextBlockMinutes!);
    final device = request.inViewerDistanceCm == null
        ? runtime.deviceGeometry
        : runtime.deviceGeometry
            .inViewer(distanceCm: request.inViewerDistanceCm!);
    final geometry = GeometryService(runtime.therapyGeometry, device);
    final port = await engineFactory(
        viewportWidthPx: request.viewportWidthPx,
        viewportHeightPx: request.viewportHeightPx);
    final sessionId = newId();
    late final BlockHandle handle;
    final driver = EngineRenderDriver(
      port,
      onStats: (s) => handle._onStats(s),
      onStageDropped: (id, m, b) => handle._onStageDropped(id, m, b),
      onFailure: (f) => handle._onFailure(f),
      onEnded: () => handle._onEnded(),
    );
    final engine = SessionEngine(
      config: SessionConfig(
        sessionId: sessionId,
        childId: child.id,
        prescription: plan.prescription!,
        contrastState: plan.contrast!,
        geometry: geometry,
        plannedMinutes: minutes,
        amblyopicEye: child.amblyopicEye,
        leftFilter: request.leftFilter,
        rightFilter: request.rightFilter,
        viewportWidthPx: request.viewportWidthPx,
        viewportHeightPx: request.viewportHeightPx,
        targetFps: device.refreshHz >= 60 && device.tier == 1 ? 60 : 30,
        deviceId: device.deviceId,
        appVersion: runtime.config.appVersion,
        contentId: request.contentId,
        encoder: request.encoder,
        displayMode: request.displayMode,
        calibrationMatrix: request.calibrationMatrix,
        brightnessFraction: request.brightnessFraction,
      ),
      driver: driver,
      clock: runtime.config.clock,
      sink: runtime.kernel,
    );
    handle = BlockHandle._(this, engine, driver, port, geometry, sessionId);
    _current = handle;
    try {
      await port.load(request.content);
      runtime.stages.attach(driver);
      runtime.kernel.sensors.attach(engine);
      await engine.start();
      handle._set(BlockPhase.playing);
    } catch (e) {
      await _release(handle);
      handle._set(BlockPhase.ended);
      rethrow;
    }
    return handle;
  }

  Future<void> _release(BlockHandle handle) async {
    if (_current != handle) return;
    _current = null;
    runtime.kernel.sensors.detach();
    runtime.stages.detach();
    await handle.driver.close();
    await handle.port.dispose();
  }
}
