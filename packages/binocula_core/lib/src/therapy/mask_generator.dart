/// Mask generation (`Specs/render/RENDER.md` section 3).
///
/// Produces the two-channel mask texture the engines sample: channel A marks
/// the region only the amblyopic eye sees, channel B the region only the
/// fellow eye sees. The output must be **bit-exact** against the golden
/// masks produced by the Python reference, which computes in 32-bit floats.
/// Every intermediate value here is therefore rounded to float32 (through a
/// [Float32List] cell) in the same order the reference performs its
/// operations. Do not "simplify" the arithmetic: the goldens will tell.
///
/// Cost: a 2400 x 1080 mask touches each blob's bounding box only, so a
/// default mask takes tens of milliseconds; the session engine generates the
/// next mask ahead of the rotation.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// xorshift32 (RENDER.md section 3.2). The draw order is normative.
final class XorShift32 {
  /// Seeds the generator; seed 0 maps to the golden-ratio constant.
  XorShift32(int seed) : _state = seed == 0 ? 0x9E3779B9 : seed & 0xFFFFFFFF;

  int _state;

  /// Current state, which is also the last value returned by [next].
  int get state => _state;

  /// Advances and returns the new 32-bit state.
  int next() {
    var s = _state;
    s ^= (s << 13) & 0xFFFFFFFF;
    s ^= s >> 17;
    s ^= (s << 5) & 0xFFFFFFFF;
    _state = s & 0xFFFFFFFF;
    return _state;
  }

  /// Uniform double in [0, 1).
  double rand() => next() / 4294967296.0;
}

/// Mask style names as in the schemas.
enum MaskStyle {
  /// Soft discs.
  blobs,

  /// Alternating stripes.
  bars,

  /// Soft squares.
  patches,
}

/// Pixel-space mask parameters (RENDER.md section 3.3).
final class MaskParams {
  /// Creates parameters.
  const MaskParams({
    required this.style,
    required this.featurePx,
    required this.softPx,
    required this.coverage,
    required this.seed,
  });

  /// Style.
  final MaskStyle style;

  /// Feature size `f`.
  final double featurePx;

  /// Soft edge `s`.
  final double softPx;

  /// Target coverage `c`.
  final double coverage;

  /// 32-bit seed.
  final int seed;
}

/// The generated mask: two float fields and the RG8 texture bytes.
final class Mask {
  Mask._(this.width, this.height, this.a, this.b);

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Channel A (amblyopic-only), row-major, float32 values in [0, 1].
  final Float32List a;

  /// Channel B (fellow-only).
  final Float32List b;

  /// Fraction of pixels with `A >= 0.5`.
  double get coverageA => _coverage(a);

  /// Fraction of pixels with `B >= 0.5`.
  double get coverageB => _coverage(b);

  double _coverage(Float32List f) {
    var n = 0;
    for (var i = 0; i < f.length; i++) {
      if (f[i] >= 0.5) n++;
    }
    return n / f.length;
  }

  /// Interleaved RG8 bytes (`R = round(A * 255)`, `G = round(B * 255)`),
  /// rounded half to even like NumPy, ready for `uploadMask`.
  Uint8List toRg8() {
    final out = Uint8List(width * height * 2);
    for (var i = 0; i < a.length; i++) {
      out[2 * i] = _toByte(a[i]);
      out[2 * i + 1] = _toByte(b[i]);
    }
    return out;
  }

  static int _toByte(double v) {
    final scaled = _f32(v * 255.0);
    final floor = scaled.floorToDouble();
    final frac = scaled - floor;
    final r = frac > 0.5
        ? floor + 1
        : (frac < 0.5 ? floor : (floor % 2 == 0 ? floor : floor + 1));
    return r.toInt().clamp(0, 255);
  }
}

final Float32List _cell = Float32List(1);

/// Rounds a double to the nearest float32 value.
double _f32(double x) {
  _cell[0] = x;
  return _cell[0];
}

/// `inside(r, s, d) = 1 - smoothstep(r - s/2, r + s/2, d)` in float32 steps,
/// exactly as the reference evaluates it: `e0`, `e1` and `e1 - e0` are
/// computed in double then cast, every array operation rounds to float32.
double _inside(double r, double s, double d32) {
  final e0 = r - s / 2.0;
  final e1 = r + s / 2.0;
  if (e0 == e1) {
    return _f32(1.0 - (d32 >= e0 ? 1.0 : 0.0));
  }
  final num_ = _f32(d32 - _f32(e0));
  final t0 = _f32(num_ / _f32(e1 - e0));
  final t = t0 < 0.0 ? 0.0 : (t0 > 1.0 ? 1.0 : t0);
  final tt = _f32(t * t);
  final poly = _f32(3.0 - _f32(2.0 * t));
  final smooth = _f32(tt * poly);
  return _f32(1.0 - smooth);
}

/// Generates a mask of [width] x [height] pixels (RENDER.md 3.5 to 3.7).
Mask generateMask(MaskParams p, int width, int height) {
  final rng = XorShift32(p.seed);
  final a = Float32List(width * height);
  final b = Float32List(width * height);
  final r = p.featurePx / 2.0;
  final s = p.softPx;
  final c = p.coverage;
  final total = width * height;

  switch (p.style) {
    case MaskStyle.blobs:
    case MaskStyle.patches:
      final cheb = p.style == MaskStyle.patches;
      // Pixels farther than reach from the centre get exactly 0 from
      // _inside, so only the bounding box needs visiting.
      final reach = r + s / 2.0 + 2.0;
      var countA = 0;
      var attempts = 0;
      while (countA / total < c && attempts < 4096) {
        final cx = rng.rand() * width;
        final cy = rng.rand() * height;
        attempts++;
        countA += _stamp(a, width, height, cx, cy, r, s, reach, cheb, null);
      }
      var countB = 0;
      attempts = 0;
      while (countB / total < c && attempts < 4096) {
        final cx = rng.rand() * width;
        final cy = rng.rand() * height;
        attempts++;
        if (_overlaps(a, width, height, cx, cy, r, s, reach, cheb)) continue;
        countB += _stamp(b, width, height, cx, cy, r, s, reach, cheb, null);
      }
    case MaskStyle.bars:
      final vertical = rng.rand() < 0.5;
      final period = p.featurePx / c;
      final phase = rng.rand() * period;
      final period32 = _f32(period);
      final halfPeriod32 = _f32(period / 2.0);
      final phase32 = _f32(phase);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final u = _f32((vertical ? x : y) + 0.5);
          final shifted = _f32(_f32(u - phase32) + halfPeriod32);
          final dA = (_f32(_mod32(shifted, period32) - halfPeriod32)).abs();
          final dB =
              (_f32(_mod32(_f32(u - phase32), period32) - halfPeriod32)).abs();
          a[y * width + x] = _inside(r, s, dA);
          b[y * width + x] = _inside(r, s, dB);
        }
      }
  }
  return Mask._(width, height, a, b);
}

/// NumPy's float32 `mod`: `fmod` then a sign fix-up, each step in float32.
double _mod32(double x, double y) {
  var m = _f32(x.remainder(y));
  if (m != 0 && (m < 0) != (y < 0)) m = _f32(m + y);
  return m;
}

/// Stamps one shape into [field] with `max`, returning how many pixels
/// crossed from below 0.5 to at or above it (the coverage delta).
int _stamp(Float32List field, int w, int h, double cx, double cy, double r,
    double s, double reach, bool cheb, Object? _) {
  final cx32 = _f32(cx), cy32 = _f32(cy);
  final x0 = math.max(0, (cx - reach).floor()),
      x1 = math.min(w - 1, (cx + reach).ceil());
  final y0 = math.max(0, (cy - reach).floor()),
      y1 = math.min(h - 1, (cy + reach).ceil());
  var delta = 0;
  for (var y = y0; y <= y1; y++) {
    final dy = _f32(_f32(y + 0.5) - cy32);
    for (var x = x0; x <= x1; x++) {
      final dx = _f32(_f32(x + 0.5) - cx32);
      final d = cheb
          ? math.max(dx.abs(), dy.abs())
          : _f32(math.sqrt(_f32(_f32(dx * dx) + _f32(dy * dy))));
      final v = _inside(r, s, d);
      final i = y * w + x;
      final old = field[i];
      if (v > old) {
        field[i] = v;
        if (old < 0.5 && v >= 0.5) delta++;
      }
    }
  }
  return delta;
}

/// True if the candidate shape's `>= 0.5` region meets [a]'s `>= 0.5` region.
bool _overlaps(Float32List a, int w, int h, double cx, double cy, double r,
    double s, double reach, bool cheb) {
  final cx32 = _f32(cx), cy32 = _f32(cy);
  final x0 = math.max(0, (cx - reach).floor()),
      x1 = math.min(w - 1, (cx + reach).ceil());
  final y0 = math.max(0, (cy - reach).floor()),
      y1 = math.min(h - 1, (cy + reach).ceil());
  for (var y = y0; y <= y1; y++) {
    final dy = _f32(_f32(y + 0.5) - cy32);
    for (var x = x0; x <= x1; x++) {
      if (a[y * w + x] < 0.5) continue;
      final dx = _f32(_f32(x + 0.5) - cx32);
      final d = cheb
          ? math.max(dx.abs(), dy.abs())
          : _f32(math.sqrt(_f32(_f32(dx * dx) + _f32(dy * dy))));
      if (_inside(r, s, d) >= 0.5) return true;
    }
  }
  return false;
}

/// Picks the style for a rotation: `styles[next() mod len(styles)]`
/// (RENDER.md 3.3), drawing from [rng].
MaskStyle pickStyle(XorShift32 rng, List<MaskStyle> styles) =>
    styles[rng.next() % styles.length];
