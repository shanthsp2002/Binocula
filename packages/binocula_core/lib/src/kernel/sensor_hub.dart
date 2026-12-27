/// The sensor hub: where feature-provided attention and distance streams
/// meet the session on screen (design section 5, Kernel; KIT-1.0.md section
/// 4 `dosePolicyHook` and `geometryProvider`).
///
/// Features hand streams to the Kernel at registration time, before any
/// session exists. The Session Shell attaches the running `SessionEngine`
/// with [attach]; from then until [detach] every attention sample is folded
/// into the engine's next tick and every distance sample is smoothed into
/// its geometry. Between sessions samples are dropped. The hub also backs
/// `context.geometry` ([KitGeometry]) with the attached session's pixels
/// per degree, so features convert degrees to pixels for the real screen.
///
/// Disabling a feature removes its streams; nothing it sent after that
/// reaches the engine.
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

import '../therapy/session_engine.dart';

/// Feeds sensor streams into the attached session.
final class SensorHub implements KitGeometry {
  final Map<String, List<StreamSubscription<Object?>>> _subscriptions =
      <String, List<StreamSubscription<Object?>>>{};
  final StreamController<double> _pxPerDegChanges =
      StreamController<double>.broadcast();
  SessionEngine? _engine;
  double? _lastPxPerDeg;

  /// Samples received while attached (for budget checks and tests).
  int attentionCount = 0;

  /// Distance samples received while attached.
  int distanceCount = 0;

  /// The engine currently receiving samples, if any.
  SessionEngine? get engine => _engine;

  /// Routes [samples] from [featureId] into the attached engine.
  void addAttention(String featureId, Stream<AttentionSampleEvent> samples) {
    _subscriptions.putIfAbsent(featureId, () => []).add(samples.listen((s) {
      final e = _engine;
      if (e == null) return;
      attentionCount++;
      e.attentionSample(
          facePresent: s.facePresent,
          gazeOnScreen: s.gazeOnScreen,
          distanceCm: s.distanceCm,
          confidence: s.confidence);
      _noteGeometry();
    }));
  }

  /// Routes [samples] from [featureId] into the attached engine's geometry.
  void addDistance(String featureId, Stream<DistanceSample> samples) {
    _subscriptions.putIfAbsent(featureId, () => []).add(samples.listen((s) {
      final e = _engine;
      if (e == null) return;
      distanceCount++;
      e.distanceSample(s.distanceCm, s.confidence);
      _noteGeometry();
    }));
  }

  /// Drops every stream [featureId] provided (on disable).
  Future<void> removeFeature(String featureId) async {
    final subs = _subscriptions.remove(featureId);
    if (subs == null) return;
    for (final s in subs) {
      await s.cancel();
    }
  }

  /// Starts forwarding samples to [engine] and announces its pixels per
  /// degree.
  void attach(SessionEngine engine) {
    _engine = engine;
    _noteGeometry(force: true);
  }

  /// Stops forwarding; `context.geometry` reads null again.
  void detach() {
    _engine = null;
    _lastPxPerDeg = null;
  }

  void _noteGeometry({bool force = false}) {
    final ppd = _engine?.config.geometry.pxPerDeg;
    if (ppd == null) return;
    if (force || _lastPxPerDeg == null || (ppd - _lastPxPerDeg!).abs() > 1e-9) {
      _lastPxPerDeg = ppd;
      _pxPerDegChanges.add(ppd);
    }
  }

  @override
  double? get pxPerDeg => _engine?.config.geometry.pxPerDeg;

  @override
  double? pxFromDeg(double degrees) {
    final ppd = pxPerDeg;
    return ppd == null ? null : degrees * ppd;
  }

  @override
  Stream<double> get changes => _pxPerDegChanges.stream;

  /// Releases every subscription.
  Future<void> dispose() async {
    for (final id in _subscriptions.keys.toList()) {
      await removeFeature(id);
    }
    await _pxPerDegChanges.close();
  }
}
