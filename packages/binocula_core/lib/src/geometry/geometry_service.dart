/// Live geometry during a session (design section 5.3, README rule 3).
///
/// Holds the [DeviceGeometry], the current viewing distance (profile default
/// or the smoothed live value from feature F4), and converts the therapy
/// constants to pixels at that distance. Tells the session engine when the
/// child has been out of range long enough to nudge (5 s) or to pause (30 s).
///
/// Smoothing: an exponential moving average with a 2 second time constant
/// over the samples F4 delivers, so one bad frame cannot jerk the mask size.
library;

import 'dart:math' as math;

import 'device_geometry.dart';
import 'geometry_calculator.dart';
import 'therapy_geometry.dart';

/// Where the current distance value comes from
/// (`events.schema.json#/$defs/GeometryChanged.distanceSource`).
enum DistanceSource {
  /// The profile's form-factor default.
  profileDefault,

  /// A smoothed camera measurement.
  measured,
}

/// Pixel sizes derived at the current distance.
final class RenderPx {
  /// Creates the set.
  const RenderPx({
    required this.pxPerDeg,
    required this.maskFeaturePx,
    required this.maskSoftEdgePx,
    required this.blurRadiusPx,
    required this.blurSigmaPx,
    required this.blurFeatherPx,
  });

  /// Pixels per degree at the current distance.
  final double pxPerDeg;

  /// Mask feature size.
  final double maskFeaturePx;

  /// Mask soft edge.
  final double maskSoftEdgePx;

  /// Blur radius.
  final double blurRadiusPx;

  /// Blur sigma.
  final double blurSigmaPx;

  /// Blur feather.
  final double blurFeatherPx;
}

/// What the distance watchdog recommends.
enum DistanceAdvice {
  /// In range, or no live measurement.
  ok,

  /// Out of range for more than 5 seconds: show the gentle nudge.
  nudge,

  /// Out of range for more than 30 seconds: pause and count nothing.
  pause,
}

/// Geometry state for one session.
final class GeometryService {
  /// Creates the service for [device] with [geometry] constants.
  GeometryService(this.geometry, this.device)
      : _distanceCm = device.defaultDistanceCm;

  /// Therapy constants.
  final TherapyGeometry geometry;

  /// This device.
  final DeviceGeometry device;

  /// Smoothing time constant for live distance.
  static const Duration smoothing = Duration(seconds: 2);

  /// Out-of-range time before the nudge.
  static const Duration nudgeAfter = Duration(seconds: 5);

  /// Out-of-range time before the pause.
  static const Duration pauseAfter = Duration(seconds: 30);

  double _distanceCm;
  double? _publishedCm;
  DistanceSource _source = DistanceSource.profileDefault;
  int? _lastSampleMono;
  int? _outOfRangeSinceMono;

  /// The distance in use.
  double get distanceCm => _distanceCm;

  /// Whether [distanceCm] is a default or a measurement.
  DistanceSource get source => _source;

  /// Pixels per degree at [distanceCm].
  double get pxPerDeg => pxPerDegAt(device.pxPerCm, _distanceCm);

  /// Whether [distanceCm] lies inside the device's allowed range.
  bool get inRange =>
      _distanceCm >= device.allowedDistanceCm[0] &&
      _distanceCm <= device.allowedDistanceCm[1];

  /// Whether [distanceCm] lies inside the tolerance band around the default.
  bool get inToleranceBand {
    final tol = geometry.toleranceFraction;
    final d = device.defaultDistanceCm;
    return _distanceCm >= d * (1 - tol) && _distanceCm <= d * (1 + tol);
  }

  /// Pixel sizes at the current distance.
  RenderPx get renderPx {
    final ppd = pxPerDeg;
    return RenderPx(
      pxPerDeg: ppd,
      maskFeaturePx: geometry.mask.featureSizeDeg * ppd,
      maskSoftEdgePx: geometry.mask.softEdgeDeg * ppd,
      blurRadiusPx: geometry.blur.radiusDeg * ppd,
      blurSigmaPx: geometry.blur.sigmaDeg * ppd,
      blurFeatherPx: geometry.blur.edgeFeatherDeg * ppd,
    );
  }

  /// Feeds one live distance sample at monotonic time [monoMs]. Samples with
  /// [confidence] below 0.5 are ignored. Returns true if the smoothed value
  /// has drifted more than 1 percent from the last value the caller
  /// published (see [geometryChangedPayload]), which is when the caller
  /// should publish `GeometryChanged` and update the engine. A slow lean-in
  /// therefore reaches the ledger in steps of about 1 percent, not only on a
  /// sudden jump.
  bool addDistanceSample(double distanceCm, double confidence, int monoMs) {
    if (confidence < 0.5 || distanceCm <= 0) return false;
    final before = _distanceCm;
    if (_source == DistanceSource.profileDefault || _lastSampleMono == null) {
      _distanceCm = distanceCm;
    } else {
      final dt = (monoMs - _lastSampleMono!).clamp(0, smoothing.inMilliseconds);
      final alpha = 1 - math.exp(-dt / smoothing.inMilliseconds);
      _distanceCm = before + alpha * (distanceCm - before);
    }
    _source = DistanceSource.measured;
    _lastSampleMono = monoMs;
    if (inRange) {
      _outOfRangeSinceMono = null;
    } else {
      _outOfRangeSinceMono ??= monoMs;
    }
    final reference = _publishedCm ?? before;
    return (_distanceCm - reference).abs() > 0.01 * reference;
  }

  /// Reverts to the profile default (F4 stopped or lost the face).
  void useDefaultDistance() {
    _distanceCm = device.defaultDistanceCm;
    _source = DistanceSource.profileDefault;
    _lastSampleMono = null;
    _outOfRangeSinceMono = null;
    _publishedCm = null;
  }

  /// What to do at monotonic time [monoMs] given how long the child has been
  /// out of range.
  DistanceAdvice advice(int monoMs) {
    final since = _outOfRangeSinceMono;
    if (since == null) return DistanceAdvice.ok;
    final elapsed = monoMs - since;
    if (elapsed >= pauseAfter.inMilliseconds) return DistanceAdvice.pause;
    if (elapsed >= nudgeAfter.inMilliseconds) return DistanceAdvice.nudge;
    return DistanceAdvice.ok;
  }

  /// Payload for a `GeometryChanged` event at the current state. Calling it
  /// marks the current distance as published for [addDistanceSample]'s
  /// drift rule.
  Map<String, Object?> geometryChangedPayload() {
    _publishedCm = _distanceCm;
    final px = renderPx;
    return <String, Object?>{
      'pxPerDeg': roundTo(px.pxPerDeg, 2),
      'distanceCm': roundTo(_distanceCm, 1),
      'distanceSource': _source.name,
      'maskFeaturePx': roundTo(px.maskFeaturePx, 1),
      'blurRadiusPx': roundTo(px.blurRadiusPx, 1),
    };
  }
}
