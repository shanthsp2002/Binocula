/// Layout numbers against the Python reference (`split_stereo`).
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f8_stereo/f8_stereo.dart';
import 'package:test/test.dart';

void main() {
  test('golden frame 320x180, ipd 12: halves fit at half scale and shift 6 px',
      () {
    // Matches render_reference.py for case 22_split_stereo_right_ipd.
    final l = splitStereoLayout(
        widthPx: 320, heightPx: 180, ipdPx: 12, amblyopicEye: 'right');
    expect(l.scale, 0.5);
    expect(l.left.widthPx, 160);
    expect(l.left.heightPx, 90);
    expect(l.left.originY, 45);
    expect(l.left.originX, -6);
    expect(l.right.originX, 166);
    expect(l.left.clipLeft, 0);
    expect(l.left.clipRight, 160);
    expect(l.right.clipRight, 320);
    expect(l.left.opticalCenterX, 74);
    expect(l.right.opticalCenterX, 246);
    expect(l.left.opticalCenterY, 90);
    expect(l.leftEyeImage, 'fellow', reason: 'the right eye is amblyopic');
    final noShift = splitStereoLayout(
        widthPx: 320, heightPx: 180, ipdPx: 0, amblyopicEye: 'left');
    expect(noShift.left.originX, 0);
    expect(noShift.right.originX, 160);
    expect(noShift.leftEyeImage, 'amblyopic');
  });

  test('distortion and encoder JSON', () {
    final (u, v) = distort(0.5, 0.0, [0.34, 0.55]);
    // r2 = 0.25; s = 1 + 0.085 + 0.034375
    expect(u, closeTo(0.5 * 1.119375, 1e-9));
    expect(v, 0.0);
    expect(distort(0, 0, [0.34, 0.55]), (0.0, 0.0));
    expect(ipdPxFor(64, 181.1), closeTo(1159.04, 0.01));
    final j =
        splitStereoEncoderJson(ipdPx: 1159.04, lensDistortion: [0.34, 0.55]);
    expect(j['type'], 'splitStereo');
    expect(j['lensDistortion'], [0.34, 0.55]);
    const r = EncoderRequest(
        viewportWidthPx: 2532,
        viewportHeightPx: 1170,
        pxPerCm: 181.1,
        amblyopicEye: 'left');
    final t = alignmentTargets(r, 1159.04);
    expect(t.right.$1 - t.left.$1, closeTo(1266 + 2 * 580, 1),
        reason: 'centres sit one half apart plus the shift');
    expect(t.radiusPx, closeTo(58.5, 0.01));
  });
}
