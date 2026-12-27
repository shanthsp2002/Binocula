/// Drives the `fixationBlur` stage from gaze (requirement D5): the fellow
/// eye is blurred around where the child looks, with sizes in degrees
/// converted through the Core's geometry so every screen gets the same
/// blur. Updates are rate limited to the frame budget and the stage is
/// disabled whenever gaze is not trusted.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Blur sizes in degrees. Defaults equal `Specs/devices/therapy_geometry.json`
/// `fixationBlur`; the app passes the Core's loaded values.
final class BlurSpec {
  /// Creates a spec.
  const BlurSpec(
      {this.radiusDeg = 2.5,
      this.sigmaDeg = 1.2,
      this.featherDeg = 0.5,
      this.minRadiusPx = 16});

  /// Disc radius.
  final double radiusDeg;

  /// Gaussian sigma.
  final double sigmaDeg;

  /// Edge feather.
  final double featherDeg;

  /// Never smaller than this on any screen.
  final double minRadiusPx;
}

/// Fewest milliseconds between stage updates (about 30 Hz).
const int minUpdateIntervalMs = 33;

/// Sends gaze to the stage handle.
final class BlurDriver {
  /// Creates a driver over [handle] and [geometry].
  BlurDriver(this.handle, this.geometry, {this.spec = const BlurSpec()});

  /// The stage.
  final StageHandle handle;

  /// Degrees to pixels.
  final KitGeometry geometry;

  /// Sizes.
  final BlurSpec spec;

  bool _enabled = false;
  int? _lastUpdateMs;

  /// Whether the driver has the stage on.
  bool get enabled => _enabled;

  /// Parameters for a gaze at ([x], [y]), or null when no session geometry.
  StageParams? params(double x, double y) {
    final ppd = geometry.pxPerDeg;
    if (ppd == null) {
      return null;
    }
    var radius = spec.radiusDeg * ppd;
    if (radius < spec.minRadiusPx) {
      radius = spec.minRadiusPx;
    }
    return <String, Object?>{
      'enabled': true,
      'center': <String, Object?>{
        'x': x.clamp(0.0, 1.0),
        'y': y.clamp(0.0, 1.0)
      },
      'radiusPx': radius,
      'sigmaPx': spec.sigmaDeg * ppd,
      'featherPx': spec.featherDeg * ppd,
      'budgetMs': 2.0,
    };
  }

  /// Points the blur at [g]; enables the stage on the first trusted sample
  /// and rate limits later updates.
  void follow(GazeSample g) {
    final p = params(g.x, g.y);
    if (p == null) {
      return;
    }
    if (!_enabled) {
      handle.enable(p);
      _enabled = true;
      _lastUpdateMs = g.tMonoMs;
      return;
    }
    if (_lastUpdateMs != null &&
        g.tMonoMs - _lastUpdateMs! < minUpdateIntervalMs) {
      return;
    }
    handle.update(p);
    _lastUpdateMs = g.tMonoMs;
  }

  /// Turns the blur off (gaze lost, degraded or session over).
  void stop() {
    if (!_enabled) {
      return;
    }
    handle.disable();
    _enabled = false;
    _lastUpdateMs = null;
  }
}
