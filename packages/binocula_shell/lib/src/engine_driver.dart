/// The engine adapter (app-shell-plan.md, B.4): the Core's `RenderDriver`
/// and the Kit's stage controller, over one `EnginePort`.
///
/// The Core builds engine parameters with every stage disabled; features
/// enable stages through their handles. This driver folds the requested
/// stages into each parameter set before it reaches the engine, re-pushes
/// when a stage changes, and marks a stage dropped when the engine says so,
/// so `isActive` tells the feature the truth. Engine reports are turned
/// into Core types for the coordinator.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';

import 'ports.dart';

/// Budgets the Kit catalogue gives the cheap stages (KIT-1.0 section 7).
const double _cheapStageBudgetMs = 0.5;

/// Drives one engine for one session.
final class EngineRenderDriver implements RenderDriver, StageController {
  /// Wraps [engine]; the callbacks receive its reports.
  EngineRenderDriver(
    this.engine, {
    this.onStats,
    this.onStageDropped,
    this.onFailure,
    this.onEnded,
  }) {
    _sub = engine.reports.listen(_onReport);
  }

  /// The engine.
  final EnginePort engine;

  /// Once-a-second statistics as the Core takes them.
  final void Function(EngineStatsSample sample)? onStats;

  /// A stage the engine dropped.
  final void Function(StageId id, double measuredMs, double budgetMs)?
      onStageDropped;

  /// An engine failure.
  final void Function(EngineFailureReport failure)? onFailure;

  /// Content finished.
  final void Function()? onEnded;

  late final StreamSubscription<EngineReport> _sub;
  Map<String, Object?>? _base;
  final Map<StageId, StageParams> _enabled = <StageId, StageParams>{};
  final Set<StageId> _dropped = <StageId>{};

  /// The last parameter set sent to the engine, or null before the first.
  Map<String, Object?>? get lastParams => _last;
  Map<String, Object?>? _last;

  @override
  Future<int> uploadMask(Uint8List rg8,
          {required int widthPx, required int heightPx}) =>
      engine.uploadMask(rg8, widthPx: widthPx, heightPx: heightPx);

  @override
  void setParams(Map<String, Object?> paramsJson) {
    _base = paramsJson;
    _push();
  }

  @override
  Future<void> play() => engine.play();

  @override
  Future<void> pause() => engine.pause();

  @override
  void enable(StageId id, StageParams params) {
    _enabled[id] = Map<String, Object?>.of(params);
    _push();
  }

  @override
  void update(StageId id, StageParams params) {
    if (!_enabled.containsKey(id)) return;
    _enabled[id] = <String, Object?>{..._enabled[id]!, ...params};
    _push();
  }

  @override
  void disable(StageId id) {
    if (_enabled.remove(id) != null) _push();
  }

  @override
  bool isActive(StageId id) =>
      _enabled.containsKey(id) && !_dropped.contains(id);

  /// Stages the engine dropped this session.
  Set<StageId> get dropped => Set.unmodifiable(_dropped);

  /// Stops listening; the engine itself is disposed by the coordinator.
  ///
  /// The subscription's cancel future is not awaited: a broadcast stream
  /// hands back a future completed in the root zone, and awaiting one of
  /// those from a zone with a fake clock (widget tests) only resumes when
  /// the real event loop turns, which stalls the block's release.
  Future<void> close() async {
    unawaited(_sub.cancel());
  }

  void _push() {
    final base = _base;
    if (base == null) return;
    final merged = Map<String, Object?>.of(base);
    final stages = <String, Object?>{
      ...((base['stages'] as Map?)?.cast<String, Object?>() ??
          const <String, Object?>{}),
    };
    for (final entry in _enabled.entries) {
      final name = entry.key.name;
      final existing =
          (stages[name] as Map?)?.cast<String, Object?>() ?? const {};
      stages[name] = <String, Object?>{
        'budgetMs': _cheapStageBudgetMs,
        ...existing,
        ...entry.value,
        'enabled': !_dropped.contains(entry.key),
      };
    }
    merged['stages'] = stages;
    _last = merged;
    engine.setParams(merged);
  }

  void _onReport(EngineReport r) {
    switch (r) {
      case EngineStatsReport():
        onStats?.call(EngineStatsSample(
          playbackPositionMs: r.positionMs,
          frameTimeP95Ms: r.frameTimeP95Ms,
          droppedFrames: r.droppedFrames,
        ));
      case EngineStageDroppedReport():
        final id = StageId.values.where((s) => s.name == r.stageId).firstOrNull;
        if (id == null) return;
        if (_dropped.add(id)) {
          _push();
          onStageDropped?.call(id, r.measuredMs, r.budgetMs);
        }
      case EngineFailureReport():
        onFailure?.call(r);
      case EngineEndedReport():
        onEnded?.call();
    }
  }
}

/// The Kernel's stage controller for the whole app: delegates to the
/// session's driver while one is attached and records requests between
/// sessions, replaying the recorded stages into the next driver so a
/// feature that enabled a stage before the block started still gets it.
final class ShellStageController implements StageController {
  final RecordingStageController _recording = RecordingStageController();
  final Map<StageId, StageParams> _requested = <StageId, StageParams>{};
  EngineRenderDriver? _driver;

  /// The driver in use, or null between sessions.
  EngineRenderDriver? get driver => _driver;

  /// Routes stage calls to [driver] and replays recorded requests into it.
  void attach(EngineRenderDriver driver) {
    _driver = driver;
    for (final e in _requested.entries) {
      driver.enable(e.key, e.value);
    }
  }

  /// Back to recording.
  void detach() => _driver = null;

  @override
  void enable(StageId id, StageParams params) {
    _requested[id] = Map<String, Object?>.of(params);
    _recording.enable(id, params);
    _driver?.enable(id, params);
  }

  @override
  void update(StageId id, StageParams params) {
    if (_requested.containsKey(id)) {
      _requested[id] = <String, Object?>{..._requested[id]!, ...params};
    }
    _recording.update(id, params);
    _driver?.update(id, params);
  }

  @override
  void disable(StageId id) {
    _requested.remove(id);
    _recording.disable(id);
    _driver?.disable(id);
  }

  @override
  bool isActive(StageId id) => _driver?.isActive(id) ?? _recording.isActive(id);
}
