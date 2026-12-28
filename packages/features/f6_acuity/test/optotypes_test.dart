/// Optotype sizing on real device numbers.
library;

import 'dart:math';

import 'package:f6_acuity/f6_acuity.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('a 6/6 optotype is 5 arcminutes with a 1 arcminute stroke', () {
    expect(arcminAt(0.0), 5.0);
    expect(arcminAt(1.0), closeTo(50.0, 1e-9));
    expect(arcminAt(0.3), closeTo(9.976, 1e-3));
    const ppd = 120.0;
    expect(sizePxAt(0.0, ppd), closeTo(10.0, 1e-9));
    expect(strokePxAt(0.0, ppd), closeTo(2.0, 1e-9));
    // Each line is 10^0.1 larger than the one below.
    expect(sizePxAt(0.1, ppd) / sizePxAt(0.0, ppd),
        closeTo(pow(10, 0.1).toDouble(), 1e-9));
  });

  test('on an iPhone 12 the floor depends on distance', () {
    final pxPerCm = iphone12PxPerCm();
    // 40 cm: about 126 px per degree, 6/6 stroke 2.1 px: 0.0 is testable.
    final near = testPxPerDeg(pxPerCm, 40);
    expect(near, closeTo(125.7, 0.5));
    expect(floorLogMarFor(near), 0.0);
    // 1 m: 6/4.8 (-0.1) stroke 2.1 px... floor at -0.3 would need 2.6 px
    // -> at 100 cm stroke at -0.3 is 314*0.5/60 = 2.6 px, so the chart
    // bottom is reachable.
    final far = testPxPerDeg(pxPerCm, 100);
    expect(floorLogMarFor(far), minLogMar);
    // 25 cm: 6/6 stroke 1.3 px, so the floor is 0.2 (stroke 2.08 px).
    final close = testPxPerDeg(pxPerCm, 25);
    expect(floorLogMarFor(close), closeTo(0.2, 1e-9));
    expect(strokePxAt(0.2, close), greaterThanOrEqualTo(minStrokePx));
    expect(strokePxAt(0.1, close), lessThan(minStrokePx));
  });

  test('the spec carries pixel sizes and crowding geometry', () {
    final s = specFor(['H', 'O'], SymbolSet.hotv, 0.3, 100, crowded: true);
    expect(s.sizePx, closeTo(sizePxAt(0.3, 100), 1e-9));
    expect(s.strokePx, closeTo(s.sizePx / 5, 1e-9));
    expect(s.crowdingGapPx, closeTo(s.sizePx * 0.5, 1e-9));
    expect(s.spacingPx, closeTo(s.sizePx * 1.5, 1e-9));
    final u = specFor(['H'], SymbolSet.hotv, 0.3, 100, crowded: false);
    expect(u.spacingPx, closeTo(u.sizePx * 2, 1e-9));
    expect(s.toJson()['symbols'], ['H', 'O']);
    expect(SymbolSet.forAge(4), SymbolSet.lea);
    expect(SymbolSet.forAge(5), SymbolSet.hotv);
  });
}
