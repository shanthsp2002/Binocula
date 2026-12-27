/// The attention policy (requirement A2; design F4 degradation rule): how
/// observations become attention samples for the dose, and when gaze is
/// trusted enough to drive the fixation blur.
///
/// - Presence: a face in view. Without a gaze model this is all the dose
///   gets (`gazeOnScreen` null, so the Core counts presence as attentive).
/// - Gaze: with a model, `gazeOnScreen` says whether the child looks at
///   the viewport; the Core counts an attentive second when any sample in
///   it was on screen.
/// - Degradation: confidence under [lowConfidence] for [degradeAfterMs]
///   drops to presence-only and disables the blur until confidence returns
///   for [recoverAfterMs].
library;

import 'package:binocula_kit/binocula_kit.dart';

import 'camera.dart';
import 'gaze.dart';

/// Confidence below this is "low".
const double lowConfidence = 0.5;

/// Low confidence for this long degrades to presence-only.
const int degradeAfterMs = 5000;

/// Good confidence for this long restores gaze.
const int recoverAfterMs = 1000;

/// Attention mode in force.
enum AttentionMode {
  /// No gaze model: presence only.
  presenceOnly,

  /// Gaze model in force and trusted.
  gaze,

  /// Gaze model present but degraded by low confidence.
  degraded,
}

/// Folds observations into attention and gaze samples.
final class AttentionPolicy {
  /// Creates a policy. [model] may be null (presence-only session).
  AttentionPolicy({this.model});

  /// The gaze model, if calibration succeeded.
  GazeModel? model;

  int? _lowSinceMs;
  int? _goodSinceMs;
  bool _degraded = false;

  /// Current mode.
  AttentionMode get mode {
    if (model == null) {
      return AttentionMode.presenceOnly;
    }
    return _degraded ? AttentionMode.degraded : AttentionMode.gaze;
  }

  /// True when the blur may follow the gaze.
  bool get gazeTrusted => mode == AttentionMode.gaze;

  /// Applies [o] with the distance [distanceCm] (null if unknown). Returns
  /// the attention sample for the dose and the gaze sample when trusted.
  ({AttentionSampleEvent attention, GazeSample? gaze}) apply(
      FaceObservation o, double? distanceCm) {
    _track(o);
    final f = model == null ? null : GazeFeatures.from(o);
    GazeSample? gaze;
    // A low-confidence frame carries no gaze even before degradation.
    if (f != null && gazeTrusted && o.confidence >= lowConfidence) {
      gaze = gazeSampleFrom(model!, f, o.confidence, o.tMonoMs);
    }
    return (
      attention: AttentionSampleEvent(
        facePresent: o.facePresent,
        confidence: o.confidence,
        gazeX: gaze?.x,
        gazeY: gaze?.y,
        gazeOnScreen: gaze?.onScreen,
        distanceCm: distanceCm,
      ),
      gaze: gaze,
    );
  }

  void _track(FaceObservation o) {
    final low = !o.facePresent || o.confidence < lowConfidence;
    if (low) {
      _goodSinceMs = null;
      _lowSinceMs ??= o.tMonoMs;
      if (!_degraded && o.tMonoMs - _lowSinceMs! >= degradeAfterMs) {
        _degraded = true;
      }
    } else {
      _lowSinceMs = null;
      _goodSinceMs ??= o.tMonoMs;
      if (_degraded && o.tMonoMs - _goodSinceMs! >= recoverAfterMs) {
        _degraded = false;
      }
    }
  }
}
