/// The numbers: distance from pupil spacing and the pinhole model, the
/// interpupillary table, field-of-view intrinsics, the butterfly path, the
/// gaze fit recovering a known mapping under noise, rejection of a poor
/// fit, on-screen judgement, and the model's round trip.
library;

import 'dart:math' as math;

import 'package:f4_gaze/f4_gaze.dart';
import 'package:test/test.dart';

void main() {
  group('distance', () {
    const cam = CameraIntrinsics(
        focalLengthPx: 600, frameWidthPx: 640, frameHeightPx: 480);
    const est = DistanceEstimator(ipdCm: 5.2, intrinsics: cam);

    test('pinhole model and its inverse', () {
      // 5.2 cm at 35 cm with f = 600 px spans 600 * 5.2 / 35 = 89.14 px.
      expect(est.pupilPxAt(35), closeTo(89.142857, 1e-6));
      final o = FaceObservation(
          tMonoMs: 0,
          facePresent: true,
          confidence: 0.9,
          interpupillaryPx: est.pupilPxAt(35));
      expect(est.estimate(o), closeTo(35, 1e-9));
      expect(est.estimate(const FaceObservation.noFace(0)), isNull);
      expect(
          est.estimate(const FaceObservation(
              tMonoMs: 0,
              facePresent: true,
              confidence: 1,
              interpupillaryPx: 1)),
          isNull,
          reason: 'implausible 3120 cm');
      expect(
          est.estimate(const FaceObservation(
              tMonoMs: 0,
              facePresent: true,
              confidence: 1,
              interpupillaryPx: 1000)),
          isNull,
          reason: 'implausible 3 cm');
    });

    test(
        'age table is monotonic and clamped; a 3 mm IPD error is about 5 percent of distance',
        () {
      expect(ipdCmForAge(1), ipdCmForAge(3));
      expect(ipdCmForAge(40), ipdCmForAge(12));
      for (var a = 4; a <= 12; a++) {
        expect(ipdCmForAge(a), greaterThan(ipdCmForAge(a - 1)));
      }
      const wrong = DistanceEstimator(ipdCm: 5.5, intrinsics: cam);
      final o = FaceObservation(
          tMonoMs: 0,
          facePresent: true,
          confidence: 1,
          interpupillaryPx: est.pupilPxAt(35));
      expect(wrong.estimate(o)! / 35, closeTo(5.5 / 5.2, 1e-9));
    });

    test('intrinsics from field of view', () {
      final c = CameraIntrinsics.fromFieldOfView(
          horizontalFovDeg: 90, frameWidthPx: 640, frameHeightPx: 480);
      expect(c.focalLengthPx, closeTo(320, 1e-3));
      final d = CameraIntrinsics.fromFieldOfView(
          horizontalFovDeg: 70, frameWidthPx: 1280, frameHeightPx: 720);
      expect(
          d.focalLengthPx, closeTo(640 / math.tan(35 * math.pi / 180), 1e-3));
    });
  });

  group('gaze', () {
    /// A synthetic child: iris offsets are a known affine function of where
    /// the butterfly is, plus noise.
    FaceObservation look(({double x, double y}) target, int t, math.Random rng,
            {double noise = 0.0, double confidence = 0.9}) =>
        FaceObservation(
          tMonoMs: t,
          facePresent: true,
          confidence: confidence,
          interpupillaryPx: 89,
          irisOffsetX:
              0.8 * (target.x - 0.5) + 0.02 + noise * (rng.nextDouble() - 0.5),
          irisOffsetY:
              0.6 * (target.y - 0.5) - 0.01 + noise * (rng.nextDouble() - 0.5),
          headYawDeg: 3.0,
          headPitchDeg: -2.0,
        );

    test('butterfly path stays on the viewport and visits both halves', () {
      var minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0;
      for (var t = 0.0; t <= calibrationSeconds; t += 0.1) {
        final p = butterflyAt(t);
        expect(p.x, inInclusiveRange(0.0, 1.0));
        expect(p.y, inInclusiveRange(0.0, 1.0));
        minX = math.min(minX, p.x);
        maxX = math.max(maxX, p.x);
        minY = math.min(minY, p.y);
        maxY = math.max(maxY, p.y);
      }
      expect(minX, lessThan(0.15));
      expect(maxX, greaterThan(0.85));
      expect(minY, lessThan(0.2));
      expect(maxY, greaterThan(0.8));
    });

    test(
        'the fit recovers a clean mapping exactly and a noisy one within a few degrees',
        () {
      // iPhone 12 viewport: 2532 x 1170 px, about 40 px per degree.
      final clean = GazeCalibration(
          viewportWidthPx: 2532, viewportHeightPx: 1170, pxPerDeg: 40);
      final noisy = GazeCalibration(
          viewportWidthPx: 2532, viewportHeightPx: 1170, pxPerDeg: 40);
      final rng = math.Random(7);
      for (var i = 0; i < 600; i++) {
        final t = i * (calibrationSeconds * 1000 / 600);
        final target = butterflyAt(t / 1000);
        clean.add(look(target, t.round(), rng), target);
        noisy.add(look(target, t.round(), rng, noise: 0.06), target);
      }
      final m = clean.fit()!;
      expect(m.pairs, 600);
      // The small ridge in the normal equations leaves a residual well under
      // a hundredth of a degree.
      expect(m.rmsErrorDeg, lessThan(0.01));
      final p = m.predict(
          const GazeFeatures(0.8 * 0.3 + 0.02, 0.6 * -0.2 - 0.01, 3, -2));
      expect(p.x, closeTo(0.8, 1e-3));
      expect(p.y, closeTo(0.3, 1e-3));
      final n = noisy.fit()!;
      expect(n.rmsErrorDeg, inInclusiveRange(1.0, 4.5),
          reason: 'noise of 6 percent eye width is a few degrees');
      expect(n.rmsErrorDeg, lessThanOrEqualTo(maxAcceptableErrorDeg));
      final back = GazeModel.fromJson(n.toJson());
      expect(back.cx, n.cx);
      expect(back.rmsErrorDeg, n.rmsErrorDeg);
    });

    test('too few pairs, low-confidence pairs and a hopeless fit are rejected',
        () {
      final cal = GazeCalibration(
          viewportWidthPx: 2532, viewportHeightPx: 1170, pxPerDeg: 40);
      final rng = math.Random(1);
      for (var i = 0; i < minCalibrationPairs - 1; i++) {
        cal.add(look(butterflyAt(i / 2), i * 500, rng), butterflyAt(i / 2));
      }
      expect(cal.fit(), isNull);
      cal.add(look(butterflyAt(0), 0, rng, confidence: 0.2), butterflyAt(0));
      expect(cal.pairs, minCalibrationPairs - 1,
          reason: 'low confidence skipped');
      cal.add(const FaceObservation.noFace(1), butterflyAt(0));
      expect(cal.pairs, minCalibrationPairs - 1);
      // A child who never follows the butterfly: features unrelated to target.
      final wild = GazeCalibration(
          viewportWidthPx: 2532, viewportHeightPx: 1170, pxPerDeg: 40);
      for (var i = 0; i < 400; i++) {
        wild.add(
            FaceObservation(
                tMonoMs: i,
                facePresent: true,
                confidence: 0.9,
                irisOffsetX: rng.nextDouble() - 0.5,
                irisOffsetY: rng.nextDouble() - 0.5),
            butterflyAt(i / 20));
      }
      expect(wild.fit()!.rmsErrorDeg, greaterThan(maxAcceptableErrorDeg));
    });

    test('on-screen judgement allows a small margin', () {
      expect(isOnScreen((x: 0.5, y: 0.5)), isTrue);
      expect(isOnScreen((x: -0.04, y: 1.04)), isTrue);
      expect(isOnScreen((x: -0.06, y: 0.5)), isFalse);
      expect(isOnScreen((x: 0.5, y: 1.2)), isFalse);
    });
  });
}
