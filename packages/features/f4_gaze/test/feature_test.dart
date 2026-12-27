/// The feature through the Kit interfaces with a hand-driven camera:
/// registration of the three capabilities and both hooks, distance into
/// the geometry hook, presence changes, the butterfly calibration from a
/// synthetic child, gaze into the blur stage and the 1 Hz bus summary with
/// schema-valid payloads, degradation stopping the blur, and session end.
library;

import 'dart:math' as math;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late MemoryStore store;
  late FakeRegistry registry;
  late FakeContext context;
  late FakeFaceSource camera;
  late F4GazeFeature f4;
  late List<AttentionSampleEvent> attention;
  late List<DistanceSample> distance;
  late List<bool> presence;
  late List<GazeSample> gaze;

  const config = GazeSessionConfig(
      childAgeYears: 6, viewportWidthPx: 2532, viewportHeightPx: 1170);

  /// A synthetic child looking at [target]; pupils 89 px apart (35 cm).
  FaceObservation look(({double x, double y}) target, int t,
          {double ipd = 89, double confidence = 0.9}) =>
      FaceObservation(
        tMonoMs: t,
        facePresent: true,
        confidence: confidence,
        interpupillaryPx: ipd,
        irisOffsetX: 0.8 * (target.x - 0.5),
        irisOffsetY: 0.6 * (target.y - 0.5),
        headYawDeg: 0,
        headPitchDeg: 0,
      );

  setUp(() async {
    store = MemoryStore();
    registry = FakeRegistry();
    context = FakeContext(store, FixedClock(DateTime.utc(2027, 1, 20, 17)));
    camera = FakeFaceSource();
    f4 = F4GazeFeature(source: camera);
    await f4.migrate(null, store);
    f4.register(registry, context);
    attention = <AttentionSampleEvent>[];
    distance = <DistanceSample>[];
    presence = <bool>[];
    gaze = <GazeSample>[];
    registry.attention!.listen(attention.add);
    registry.distance!.listen(distance.add);
    f4.facePresent.listen(presence.add);
    f4.gazeSamples.listen(gaze.add);
  });

  test('registers three capabilities and both hooks', () {
    expect(
        registry.provided.keys,
        containsAll(
            [Capability.presence, Capability.gaze, Capability.distance]));
    expect(registry.provided[Capability.gaze], same(f4));
    expect(registry.attention, isNotNull);
    expect(registry.distance, isNotNull);
    expect(f4.accuracyDeg, isNull);
    expect(f4.mode, isNull);
  });

  test(
      'distance first: samples reach the geometry hook, presence toggles, summaries once a second',
      () async {
    await f4.beginSession(config);
    expect(camera.starts, 1);
    expect(f4.mode, AttentionMode.presenceOnly);
    for (var t = 0; t < 2000; t += 33) {
      await camera.emit(look((x: 0.5, y: 0.5), t, ipd: t < 1000 ? 89 : 78));
    }
    await camera.emit(const FaceObservation.noFace(2033));
    await camera.emit(const FaceObservation.noFace(2066));
    await camera.emit(look((x: 0.5, y: 0.5), 2099, ipd: 78));
    expect(distance.first.distanceCm, closeTo(600 * 5.2 / 89, 1e-9));
    expect(distance.last.distanceCm, closeTo(600 * 5.2 / 78, 1e-9));
    expect(distance.length, attention.where((a) => a.facePresent).length);
    expect(presence, [true, false, true]);
    expect(attention.where((a) => !a.facePresent).length, 2);
    expect(attention.every((a) => a.gazeOnScreen == null), isTrue,
        reason: 'presence only');
    // Bus summaries at t = 0, 1023 and 2033 only.
    expect(context.published.length, 3);
    for (final e in context.published) {
      expect(validateEvent('AttentionSample', e.toJson()), isEmpty);
    }
    expect(f4.samplesThisSession, attention.length);
    await f4.endSession();
    await Future<void>.delayed(Duration.zero);
    expect(camera.stops, 1);
    expect(presence.last, isFalse, reason: 'session end reports the face gone');
    expect(f4.mode, isNull);
  });

  test('calibration yields a model, gaze drives the blur, degradation stops it',
      () async {
    await f4.beginSession(config);
    final calibration = f4.calibrate(durationMs: 20000);
    // The child follows the butterfly for 20 seconds at 30 Hz.
    var t = 0;
    // The sample at or past 20 s closes the calibration.
    for (; t <= 20100; t += 33) {
      await camera.emit(look(butterflyAt(t / 1000), t));
    }
    final accuracy = await calibration;
    expect(accuracy, isNotNull);
    expect(accuracy!, lessThan(0.01), reason: 'noise-free synthetic child');
    expect(f4.accuracyDeg, accuracy);
    expect(f4.mode, AttentionMode.gaze);
    expect(await store.get('sessionsCalibrated'), '1');
    expect(context.logger.lines, contains('info gaze calibration'));

    // The frames after the 20-second mark already carried trusted gaze, so
    // the blur is on; a look at (0.25, 0.75) moves it there.
    expect(registry.blur.calls.first, 'enable');
    expect(registry.blur.calls, isNot(contains('disable')));
    await camera.emit(look((x: 0.25, y: 0.75), t += 33));
    expect(registry.blur.calls.last, 'update');
    expect((registry.blur.last!['center']! as Map)['x'], closeTo(0.25, 1e-3));
    expect(registry.blur.last!['radiusPx'], closeTo(2.5 * 40, 1e-9));
    expect(gaze.last.onScreen, isTrue);
    expect(attention.last.gazeOnScreen, isTrue);
    // Looks far off screen: blur off, attention says off screen.
    await camera.emit(look((x: 1.6, y: 0.5), t += 33));
    expect(registry.blur.calls.last, 'disable');
    expect(attention.last.gazeOnScreen, isFalse);
    expect(attention.last.facePresent, isTrue);
    // Back on screen, then five seconds of poor landmarks: degraded.
    await camera.emit(look((x: 0.5, y: 0.5), t += 33));
    expect(registry.blur.calls.last, 'enable');
    for (var u = 0; u <= 5000; u += 100) {
      await camera.emit(look((x: 0.5, y: 0.5), t += 100, confidence: 0.2));
    }
    expect(f4.mode, AttentionMode.degraded);
    expect(registry.blur.calls.last, 'disable');
    expect(attention.last.gazeOnScreen, isNull,
        reason: 'presence only while degraded');
    expect(gaze.last.tMonoMs, lessThan(t - 5000),
        reason: 'no gaze samples while degraded');
    await f4.endSession();
    expect(registry.blur.active, isFalse);
  });

  test('a child who ignores the butterfly leaves the session presence-only',
      () async {
    await f4.beginSession(config);
    final calibration = f4.calibrate(durationMs: 20000);
    final rng = math.Random(3);
    for (var t = 0; t <= 20100; t += 33) {
      await camera.emit(FaceObservation(
          tMonoMs: t,
          facePresent: true,
          confidence: 0.9,
          interpupillaryPx: 89,
          irisOffsetX: rng.nextDouble() - 0.5,
          irisOffsetY: rng.nextDouble() - 0.5));
    }
    expect(await calibration, isNull);
    expect(f4.mode, AttentionMode.presenceOnly);
    expect(f4.accuracyDeg, isNull);
    await camera.emit(look((x: 0.5, y: 0.5), 20100));
    expect(registry.blur.calls, isEmpty);
    expect(attention.last.gazeOnScreen, isNull);
    await f4.dispose();
    expect(camera.stops, 1);
  });
}
