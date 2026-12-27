/// Stage handles (KIT-1.0.md section 7) and the controller behind them.
///
/// A feature receives a [StageHandle] from the registry; every call goes to
/// the [StageController], which the Session Shell implements by folding the
/// stage into the next engine parameter set. Outside a session the
/// controller is the [RecordingStageController], which only remembers the
/// requested state so the shell can apply it when a session starts.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Receives stage requests from handles.
abstract interface class StageController {
  /// Enable [id] with [params].
  void enable(StageId id, StageParams params);

  /// Update [id].
  void update(StageId id, StageParams params);

  /// Disable [id].
  void disable(StageId id);

  /// True while the engine runs [id].
  bool isActive(StageId id);
}

/// Remembers the requested state of each stage; the default controller.
final class RecordingStageController implements StageController {
  final Map<StageId, StageParams> _enabled = <StageId, StageParams>{};
  final Set<StageId> _dropped = <StageId>{};

  /// Stages requested on, with their latest parameters.
  Map<StageId, StageParams> get enabled => Map.unmodifiable(_enabled);

  @override
  void enable(StageId id, StageParams params) {
    _dropped.remove(id);
    _enabled[id] = Map.of(params);
  }

  @override
  void update(StageId id, StageParams params) {
    if (_enabled.containsKey(id)) _enabled[id] = Map.of(params);
  }

  @override
  void disable(StageId id) => _enabled.remove(id);

  @override
  bool isActive(StageId id) =>
      _enabled.containsKey(id) && !_dropped.contains(id);

  /// Marks [id] dropped by the engine (a `StageDropped` event follows).
  void markDropped(StageId id) => _dropped.add(id);
}

/// The handle a feature holds.
final class KernelStageHandle implements StageHandle {
  /// Creates a handle on [id] routed to [controller].
  KernelStageHandle(this.id, this.controller);

  @override
  final StageId id;

  /// Where calls go.
  final StageController controller;

  @override
  bool get isActive => controller.isActive(id);

  @override
  void enable(StageParams params) => controller.enable(id, params);

  @override
  void update(StageParams params) => controller.update(id, params);

  @override
  void disable() => controller.disable(id);
}
