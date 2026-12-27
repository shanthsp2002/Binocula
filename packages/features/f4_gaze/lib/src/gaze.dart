/// Gaze estimation: the butterfly calibration and the model it produces
/// (design F4 method: "20-second follow-the-butterfly calibration per
/// session; expected accuracy 2 to 4 degrees").
///
/// Gaze features from the camera (iris offsets, head pose) are mapped to a
/// point on the viewport by an affine model fitted by least squares on the
/// pairs collected while the child follows a butterfly along a known path.
/// The fit's residual, converted to degrees with the session's pixels per
/// degree, is the accuracy estimate; a model worse than
/// [maxAcceptableErrorDeg] is rejected and the session runs presence-only.
///
/// The affine form is deliberate: with 20 seconds of data a richer model
/// overfits, and 2 to 4 degrees is all the fixation blur needs (its radius
/// is 2.5 degrees around the estimate).
library;

import 'dart:math' as math;

import 'package:binocula_kit/binocula_kit.dart';

import 'camera.dart';

/// Gaze features from one observation.
final class GazeFeatures {
  /// Creates features.
  const GazeFeatures(this.irisX, this.irisY, this.yawDeg, this.pitchDeg);

  /// From an observation, or null without eye landmarks.
  static GazeFeatures? from(FaceObservation o) {
    if (!o.facePresent || o.irisOffsetX == null || o.irisOffsetY == null) {
      return null;
    }
    return GazeFeatures(
        o.irisOffsetX!, o.irisOffsetY!, o.headYawDeg ?? 0, o.headPitchDeg ?? 0);
  }

  /// Horizontal iris offset.
  final double irisX;

  /// Vertical iris offset.
  final double irisY;

  /// Head yaw.
  final double yawDeg;

  /// Head pitch.
  final double pitchDeg;

  /// The regressor row: 1, irisX, irisY, yaw/30, pitch/30.
  List<double> get row => <double>[1, irisX, irisY, yawDeg / 30, pitchDeg / 30];
}

/// Calibration pairs over this error are rejected.
const double maxAcceptableErrorDeg = 5.0;

/// Fewest pairs for a fit (five unknowns per axis, so a margin).
const int minCalibrationPairs = 30;

/// Butterfly path: where the butterfly is at [t] seconds into the
/// 20-second calibration, normalised to the viewport. A figure of eight
/// that visits the corners and the centre.
({double x, double y}) butterflyAt(double t) {
  final phase = (t / calibrationSeconds).clamp(0.0, 1.0) * 2 * math.pi;
  return (x: 0.5 + 0.4 * math.sin(phase), y: 0.5 + 0.35 * math.sin(2 * phase));
}

/// Length of the calibration.
const double calibrationSeconds = 20.0;

/// A fitted mapping from features to viewport point.
final class GazeModel {
  /// Creates a model from the two coefficient rows.
  const GazeModel(
      {required this.cx,
      required this.cy,
      required this.rmsErrorDeg,
      required this.pairs});

  /// Coefficients for x (five).
  final List<double> cx;

  /// Coefficients for y (five).
  final List<double> cy;

  /// Residual of the fit in degrees.
  final double rmsErrorDeg;

  /// Pairs used.
  final int pairs;

  /// Maps [f] to a viewport point (may fall outside 0 to 1).
  ({double x, double y}) predict(GazeFeatures f) {
    final r = f.row;
    var x = 0.0, y = 0.0;
    for (var i = 0; i < 5; i++) {
      x += cx[i] * r[i];
      y += cy[i] * r[i];
    }
    return (x: x, y: y);
  }

  /// Stored form.
  Map<String, Object?> toJson() => <String, Object?>{
        'cx': cx,
        'cy': cy,
        'rmsErrorDeg': rmsErrorDeg,
        'pairs': pairs
      };

  /// Parses the stored form.
  factory GazeModel.fromJson(Map<String, Object?> j) => GazeModel(
        cx: (j['cx']! as List<Object?>)
            .cast<num>()
            .map((n) => n.toDouble())
            .toList(),
        cy: (j['cy']! as List<Object?>)
            .cast<num>()
            .map((n) => n.toDouble())
            .toList(),
        rmsErrorDeg: (j['rmsErrorDeg']! as num).toDouble(),
        pairs: j['pairs']! as int,
      );
}

/// Margin outside the viewport still counted as on screen (the blur radius
/// covers it and detectors jitter at the edges).
const double onScreenMargin = 0.05;

/// True when [p] lies on the viewport within [onScreenMargin].
bool isOnScreen(({double x, double y}) p) =>
    p.x >= -onScreenMargin &&
    p.x <= 1 + onScreenMargin &&
    p.y >= -onScreenMargin &&
    p.y <= 1 + onScreenMargin;

/// Collects pairs and fits a [GazeModel].
final class GazeCalibration {
  /// Creates a calibration. [viewportWidthPx], [viewportHeightPx] and
  /// [pxPerDeg] convert the residual to degrees.
  GazeCalibration(
      {required this.viewportWidthPx,
      required this.viewportHeightPx,
      required this.pxPerDeg});

  /// Viewport width.
  final double viewportWidthPx;

  /// Viewport height.
  final double viewportHeightPx;

  /// Pixels per degree at calibration time.
  final double pxPerDeg;

  final List<GazeFeatures> _features = <GazeFeatures>[];
  final List<({double x, double y})> _targets = <({double x, double y})>[];

  /// Pairs collected.
  int get pairs => _features.length;

  /// Adds the observation [o] taken while the butterfly was at [target].
  /// Observations without eye landmarks or under 0.5 confidence are skipped.
  void add(FaceObservation o, ({double x, double y}) target) {
    final f = GazeFeatures.from(o);
    if (f == null || o.confidence < 0.5) {
      return;
    }
    _features.add(f);
    _targets.add(target);
  }

  /// Fits the model. Returns null with too few pairs or a singular system.
  GazeModel? fit() {
    if (pairs < minCalibrationPairs) {
      return null;
    }
    final cx = _solve((t) => t.x);
    final cy = _solve((t) => t.y);
    if (cx == null || cy == null) {
      return null;
    }
    final model = GazeModel(cx: cx, cy: cy, rmsErrorDeg: 0, pairs: pairs);
    var sum = 0.0;
    for (var i = 0; i < pairs; i++) {
      final p = model.predict(_features[i]);
      final dx = (p.x - _targets[i].x) * viewportWidthPx;
      final dy = (p.y - _targets[i].y) * viewportHeightPx;
      sum += dx * dx + dy * dy;
    }
    final rmsPx = math.sqrt(sum / pairs);
    return GazeModel(
        cx: cx, cy: cy, rmsErrorDeg: rmsPx / pxPerDeg, pairs: pairs);
  }

  /// Ordinary least squares via the normal equations (5 by 5, Gaussian
  /// elimination with partial pivoting and a small ridge for stability).
  List<double>? _solve(double Function(({double x, double y})) pick) {
    const n = 5;
    final ata = List.generate(n, (_) => List.filled(n, 0.0));
    final atb = List.filled(n, 0.0);
    for (var k = 0; k < pairs; k++) {
      final r = _features[k].row;
      final b = pick(_targets[k]);
      for (var i = 0; i < n; i++) {
        atb[i] += r[i] * b;
        for (var j = 0; j < n; j++) {
          ata[i][j] += r[i] * r[j];
        }
      }
    }
    for (var i = 1; i < n; i++) {
      ata[i][i] += 1e-6 * pairs;
    }
    for (var col = 0; col < n; col++) {
      var pivot = col;
      for (var r = col + 1; r < n; r++) {
        if (ata[r][col].abs() > ata[pivot][col].abs()) {
          pivot = r;
        }
      }
      if (ata[pivot][col].abs() < 1e-12) {
        return null;
      }
      if (pivot != col) {
        final tmp = ata[col];
        ata[col] = ata[pivot];
        ata[pivot] = tmp;
        final tb = atb[col];
        atb[col] = atb[pivot];
        atb[pivot] = tb;
      }
      for (var r = col + 1; r < n; r++) {
        final f = ata[r][col] / ata[col][col];
        for (var c = col; c < n; c++) {
          ata[r][c] -= f * ata[col][c];
        }
        atb[r] -= f * atb[col];
      }
    }
    final x = List.filled(n, 0.0);
    for (var i = n - 1; i >= 0; i--) {
      var s = atb[i];
      for (var j = i + 1; j < n; j++) {
        s -= ata[i][j] * x[j];
      }
      x[i] = s / ata[i][i];
    }
    return x;
  }
}

/// Turns a model's prediction into a [GazeSample].
GazeSample gazeSampleFrom(
    GazeModel model, GazeFeatures f, double confidence, int tMonoMs) {
  final p = model.predict(f);
  return GazeSample(
      x: p.x,
      y: p.y,
      onScreen: isOnScreen(p),
      confidence: confidence,
      tMonoMs: tMonoMs);
}
