/// The crosstalk model: threshold-to-leak conversion and its inverse, the
/// compensation matrix cancelling the leaks exactly for the luma encoder,
/// and the unsuitable-glasses rule.
library;

import 'package:f1_calibration/f1_calibration.dart';
import 'package:test/test.dart';

void main() {
  test('leak from threshold is monotonic and bounded, and inverts', () {
    double? previous;
    for (var i = 0; i < patchLevels.length; i++) {
      final leak = leakFromThreshold(i);
      expect(leak, inInclusiveRange(0, 1));
      if (previous != null) {
        expect(leak, lessThanOrEqualTo(previous));
        if (previous < 1) expect(leak, lessThan(previous));
      }
      previous = leak;
    }
    expect(leakFromThreshold(null), 0);
    // Full-drive patch visible means the leak is at the detection threshold.
    expect(leakFromThreshold(patchLevels.length - 1),
        closeTo(detectionThreshold, 1e-12));
    for (final leak in [0.02, 0.05, 0.08, 0.15, 0.25]) {
      final idx = thresholdFromLeak(leak)!;
      final back = leakFromThreshold(idx);
      // Quantised to the staircase: the recovered leak is the smallest the
      // staircase can report at or above the true leak's threshold patch.
      expect(back, greaterThanOrEqualTo(leak * 0.8));
      expect(back, lessThanOrEqualTo(leak * 1.6));
    }
    expect(thresholdFromLeak(0.005), isNull);
  });

  test('perfect glasses give the identity matrix', () {
    const m = CrosstalkMeasurement(
        greenThroughRed: 0, blueThroughRed: 0, redThroughOther: 0);
    expect(m.compensationMatrix(), [1, 0, 0, 0, 1, 0, 0, 0, 1]);
    expect(m.unsuitable, isFalse);
    expect(m.maxLeak, 0);
  });

  test('the matrix cancels crosstalk exactly for the luma encoder', () {
    const m = CrosstalkMeasurement(
        greenThroughRed: 0.06, blueThroughRed: 0.03, redThroughOther: 0.08);
    final comp = m.compensationMatrix();
    for (final a in [0.0, 0.3, 0.7, 1.0]) {
      for (final f in [0.0, 0.2, 0.6, 1.0]) {
        final out = applyMatrix3(comp, [a, f, f]);
        expect(m.perceivedByRedEye(out), closeTo(a, 1e-9),
            reason: 'A=$a F=$f red eye');
        expect(m.perceivedByOtherEye(out), closeTo(f, 1e-9),
            reason: 'A=$a F=$f other eye');
      }
    }
    // Without compensation the leak is there.
    expect(m.perceivedByRedEye([0, 1, 1]), closeTo(0.09, 1e-12));
    expect(m.perceivedByOtherEye([1, 0, 0]), closeTo(0.08, 1e-12));
  });

  test('unsuitable glasses are flagged and extreme leaks refuse a matrix', () {
    const bad = CrosstalkMeasurement(
        greenThroughRed: 0.25, blueThroughRed: 0.10, redThroughOther: 0.05);
    expect(bad.unsuitable, isTrue);
    expect(bad.maxLeak, closeTo(0.35, 1e-12));
    expect(bad.compensationMatrix(), isNotNull);
    const impossible = CrosstalkMeasurement(
        greenThroughRed: 1, blueThroughRed: 0.5, redThroughOther: 1);
    expect(impossible.compensationMatrix, throwsStateError);
  });

  test('clamping after the matrix only affects dark pixels of the other image',
      () {
    const m = CrosstalkMeasurement(
        greenThroughRed: 0.05, blueThroughRed: 0.02, redThroughOther: 0.05);
    final out = clampRgb(applyMatrix3(m.compensationMatrix(), [0, 0.9, 0.9]));
    expect(out[0], 0, reason: 'negative red clamped');
    expect(out[1], closeTo(0.9 / (1 - 0.07 * 0.05), 1e-9));
    expect(clampRgb(applyMatrix3(m.compensationMatrix(), [0, 1, 1]))[1], 1.0,
        reason: 'unit gain clamps at white');
  });

  test('measurement round-trips through JSON', () {
    const m = CrosstalkMeasurement(
        greenThroughRed: 0.06, blueThroughRed: 0.03, redThroughOther: 0.08);
    expect(CrosstalkMeasurement.fromJson(m.toJson()).toJson(), m.toJson());
  });
}
