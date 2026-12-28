/// Split-stereo layout (RENDER.md section 7.2), as the engines draw it and
/// as the alignment screen shows it: where each half-image sits, how big
/// it is, and where the optical centres fall. Mirrors
/// `Specs/render/render_reference.py::split_stereo` exactly so a shell or
/// shader author can check their numbers against these.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// One half of the viewport.
final class HalfLayout {
  /// Creates a half layout.
  const HalfLayout({
    required this.originX,
    required this.originY,
    required this.widthPx,
    required this.heightPx,
    required this.opticalCenterX,
    required this.opticalCenterY,
    required this.clipLeft,
    required this.clipRight,
  });

  /// Left edge of the fitted image in viewport pixels (may lie outside the
  /// half; the half clips it).
  final int originX;

  /// Top edge of the fitted image.
  final int originY;

  /// Fitted image width.
  final int widthPx;

  /// Fitted image height.
  final int heightPx;

  /// Where the lens centre falls, in viewport pixels.
  final double opticalCenterX;

  /// Vertical optical centre.
  final double opticalCenterY;

  /// Left clip bound of this half.
  final int clipLeft;

  /// Right clip bound (exclusive).
  final int clipRight;

  /// JSON for the shell.
  Map<String, Object?> toJson() => <String, Object?>{
        'originX': originX,
        'originY': originY,
        'widthPx': widthPx,
        'heightPx': heightPx,
        'opticalCenterX': opticalCenterX,
        'opticalCenterY': opticalCenterY,
        'clipLeft': clipLeft,
        'clipRight': clipRight,
      };
}

/// Both halves.
final class SplitStereoLayout {
  /// Creates a layout.
  const SplitStereoLayout(
      {required this.left,
      required this.right,
      required this.leftEyeImage,
      required this.scale});

  /// Left half (the left eye's image).
  final HalfLayout left;

  /// Right half.
  final HalfLayout right;

  /// Which image the left half shows: `amblyopic` or `fellow`.
  final String leftEyeImage;

  /// Scale applied to the source frame to fit a half.
  final double scale;
}

/// Computes the layout for a viewport of [widthPx] by [heightPx] showing a
/// source frame of the same size, shifted outward by [ipdPx] in total.
SplitStereoLayout splitStereoLayout({
  required int widthPx,
  required int heightPx,
  required double ipdPx,
  required String amblyopicEye,
}) {
  final halfW = widthPx ~/ 2;
  final scale = halfW / widthPx;
  final dw = (widthPx * scale).round();
  final dh = (heightPx * scale).round();
  final shift = (ipdPx / 2).round();
  final oy = (heightPx - dh) ~/ 2;
  HalfLayout half(int idx) {
    final ox = idx * halfW + (halfW - dw) ~/ 2 + (idx == 0 ? -shift : shift);
    return HalfLayout(
      originX: ox,
      originY: oy,
      widthPx: dw,
      heightPx: dh,
      opticalCenterX: ox + dw / 2,
      opticalCenterY: oy + dh / 2,
      clipLeft: idx * halfW,
      clipRight: (idx + 1) * halfW,
    );
  }

  return SplitStereoLayout(
    left: half(0),
    right: half(1),
    leftEyeImage: amblyopicEye == 'left' ? 'amblyopic' : 'fellow',
    scale: scale,
  );
}

/// The lens separation in pixels for [pxPerCm].
double ipdPxFor(double lensSeparationMm, double pxPerCm) =>
    lensSeparationMm / 10.0 * pxPerCm;

/// Applies Brown-Conrady distortion to a point normalised to a half's
/// centre and half-height: where the shader samples for output `(u, v)`.
(double, double) distort(double u, double v, List<double> k) {
  final r2 = u * u + v * v;
  final s = 1.0 + k[0] * r2 + k[1] * r2 * r2;
  return (u * s, v * s);
}

/// The encoder object for the engine (`engine_params.schema.json`).
Map<String, Object?> splitStereoEncoderJson(
        {required double ipdPx, required List<double> lensDistortion}) =>
    <String, Object?>{
      'type': 'splitStereo',
      'ipdPx': ipdPx,
      'lensDistortion': lensDistortion,
    };

/// Alignment targets the parent lines up with the lenses: a ring at each
/// optical centre, radius a tenth of the half height.
final class AlignmentTargets {
  /// Creates targets.
  const AlignmentTargets(
      {required this.left, required this.right, required this.radiusPx});

  /// Left ring centre `(x, y)`.
  final (double, double) left;

  /// Right ring centre.
  final (double, double) right;

  /// Ring radius.
  final double radiusPx;
}

/// Targets for the layout the encoder request would produce.
AlignmentTargets alignmentTargets(EncoderRequest r, double ipdPx) {
  final l = splitStereoLayout(
      widthPx: r.viewportWidthPx,
      heightPx: r.viewportHeightPx,
      ipdPx: ipdPx,
      amblyopicEye: r.amblyopicEye);
  return AlignmentTargets(
    left: (l.left.opticalCenterX, l.left.opticalCenterY),
    right: (l.right.opticalCenterX, l.right.opticalCenterY),
    radiusPx: l.left.heightPx / 10,
  );
}
