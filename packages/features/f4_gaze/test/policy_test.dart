/// The attention policy's modes and degradation timing, and the blur
/// driver's parameters, rate limit and stop.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  const identity = GazeModel(
      cx: [0.5, 1, 0, 0, 0],
      cy: [0.5, 0, 1, 0, 0],
      rmsErrorDeg: 2.0,
      pairs: 100);

  FaceObservation obs(int t,
          {bool face = true,
          double conf = 0.9,
          double ix = 0.0,
          double iy = 0.0}) =>
      FaceObservation(
          tMonoMs: t,
          facePresent: face,
          confidence: conf,
          interpupillaryPx: 89,
          irisOffsetX: ix,
          irisOffsetY: iy);

  group('AttentionPolicy', () {
    test('presence only without a model', () {
      final p = AttentionPolicy();
      expect(p.mode, AttentionMode.presenceOnly);
      final r = p.apply(obs(0), 35);
      expect(r.gaze, isNull);
      expect(r.attention.facePresent, isTrue);
      expect(r.attention.gazeOnScreen, isNull);
      expect(r.attention.distanceCm, 35);
      final away = p.apply(const FaceObservation.noFace(33), null);
      expect(away.attention.facePresent, isFalse);
    });

    test('gaze with a model, off screen when the point leaves the viewport',
        () {
      final p = AttentionPolicy(model: identity);
      expect(p.mode, AttentionMode.gaze);
      final on = p.apply(obs(0, ix: 0.2, iy: -0.1), 35);
      expect(on.gaze!.x, closeTo(0.7, 1e-9));
      expect(on.gaze!.y, closeTo(0.4, 1e-9));
      expect(on.gaze!.onScreen, isTrue);
      expect(on.attention.gazeOnScreen, isTrue);
      final off = p.apply(obs(33, ix: 0.9), 35);
      expect(off.gaze!.onScreen, isFalse);
      expect(off.attention.gazeOnScreen, isFalse);
      expect(off.attention.toJson()['gazePoint'], {'x': 1.0, 'y': 0.5},
          reason: 'clamped for the schema');
    });

    test(
        'five seconds of low confidence degrades to presence only; one good second restores',
        () {
      final p = AttentionPolicy(model: identity);
      var t = 0;
      for (; t < 4999; t += 33) {
        expect(p.apply(obs(t, conf: 0.3), 35).gaze, isNull,
            reason: 'low-confidence samples carry no gaze');
        expect(p.mode, AttentionMode.gaze, reason: 'not yet degraded at $t');
      }
      p.apply(obs(5000, conf: 0.3), 35);
      expect(p.mode, AttentionMode.degraded);
      expect(p.gazeTrusted, isFalse);
      // Good samples: trusted again after 1000 ms of them.
      p.apply(obs(5033), 35);
      expect(p.mode, AttentionMode.degraded);
      expect(p.apply(obs(5033), 35).gaze, isNull);
      p.apply(obs(6033), 35);
      expect(p.mode, AttentionMode.gaze);
      expect(p.apply(obs(6066), 35).gaze, isNotNull);
      // A lost face counts as low confidence too.
      for (var u = 7000; u <= 12000; u += 500) {
        p.apply(FaceObservation.noFace(u), null);
      }
      expect(p.mode, AttentionMode.degraded);
    });
  });

  group('BlurDriver', () {
    test(
        'parameters in pixels from degrees, enable then rate-limited updates, stop',
        () {
      final handle = FakeStageHandle(StageId.fixationBlur);
      final geometry = FakeGeometry()..ppd = 40;
      final d = BlurDriver(handle, geometry);
      final p = d.params(0.3, 0.6)!;
      expect(p['radiusPx'], closeTo(100, 1e-9));
      expect(p['sigmaPx'], closeTo(48, 1e-9));
      expect(p['featherPx'], closeTo(20, 1e-9));
      expect(p['center'], {'x': 0.3, 'y': 0.6});
      expect(p['enabled'], isTrue);
      expect(p['budgetMs'], 2.0);
      d.follow(const GazeSample(
          x: 0.3, y: 0.6, onScreen: true, confidence: 0.9, tMonoMs: 0));
      d.follow(const GazeSample(
          x: 0.31, y: 0.6, onScreen: true, confidence: 0.9, tMonoMs: 10));
      d.follow(const GazeSample(
          x: 0.32, y: 0.6, onScreen: true, confidence: 0.9, tMonoMs: 40));
      expect(handle.calls, ['enable', 'update']);
      expect((handle.last!['center']! as Map)['x'], 0.32);
      d.stop();
      d.stop();
      expect(handle.calls, ['enable', 'update', 'disable']);
      expect(d.enabled, isFalse);
      // Tiny screens never go below the minimum radius; no geometry, no params.
      geometry.ppd = 4;
      expect(d.params(0.5, 0.5)!['radiusPx'], 16.0);
      geometry.ppd = null;
      expect(d.params(0.5, 0.5), isNull);
      d.follow(const GazeSample(
          x: 0.3, y: 0.6, onScreen: true, confidence: 0.9, tMonoMs: 100));
      expect(handle.calls.length, 3);
    });
  });
}
