/// Live distance smoothing, range checks, nudge and pause timing, and the
/// GeometryChanged payload.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

void main() {
  final geometry =
      TherapyGeometry.fromJson(readJson('Specs/devices/therapy_geometry.json'));
  final profiles =
      DisplayProfiles.fromJson(readJson('Specs/devices/display_profiles.json'));
  late GeometryService service;

  setUp(() {
    final device = DeviceGeometry.fromProfile(profiles.byId('iphone_12')!,
        deviceId: 'dev',
        geometryVersion: geometry.version,
        updatedAt: '2027-01-12T16:00:00.000Z');
    service = GeometryService(geometry, device);
  });

  test('starts at the profile default and converts degrees to pixels', () {
    expect(service.distanceCm, 35.0);
    expect(service.source, DistanceSource.profileDefault);
    expect(service.pxPerDeg, closeTo(109.97, 0.01));
    expect(service.renderPx.maskFeaturePx, closeTo(329.9, 0.1));
    expect(service.renderPx.blurRadiusPx, closeTo(274.9, 0.1));
    expect(service.inRange, isTrue);
    expect(service.inToleranceBand, isTrue);
    expect(service.advice(0), DistanceAdvice.ok);
  });

  test('first sample is taken as is; later samples are smoothed over 2 s', () {
    expect(service.addDistanceSample(30, 0.9, 0), isTrue);
    expect(service.distanceCm, 30);
    expect(service.source, DistanceSource.measured);
    // A jump to 40 after 100 ms moves only a fraction of the way.
    service.addDistanceSample(40, 0.9, 100);
    expect(service.distanceCm, greaterThan(30));
    expect(service.distanceCm, lessThan(31));
    // After several seconds of 40 it converges.
    for (var t = 200; t <= 10000; t += 100) {
      service.addDistanceSample(40, 0.9, t);
    }
    expect(service.distanceCm, closeTo(40, 0.1));
    expect(service.pxPerDeg,
        closeTo(pxPerDegAt(service.device.pxPerCm, service.distanceCm), 1e-9));
  });

  test('a slow drift is published in steps of about 1 percent', () {
    // The first sample equals the profile default: nothing to publish.
    expect(service.addDistanceSample(35, 0.9, 0), isFalse);
    service.geometryChangedPayload();
    // Lean in to 25 cm at 30 Hz: each sample moves the smoothed value by
    // well under 1 percent, yet the drift must still reach the ledger.
    var publishes = 0;
    var t = 0;
    for (var i = 0; i < 120; i++) {
      t += 33;
      if (service.addDistanceSample(25, 0.9, t)) {
        publishes++;
        service.geometryChangedPayload();
      }
    }
    expect(service.distanceCm, closeTo(26.4, 0.2));
    expect(publishes, inInclusiveRange(10, 40));
    final payload = service.geometryChangedPayload();
    expect(payload['distanceCm'], closeTo(26.4, 0.2));
    // Holding still publishes nothing more.
    for (var i = 0; i < 30; i++) {
      t += 33;
      expect(service.addDistanceSample(26.4, 0.9, t), isFalse);
    }
  });

  test('low-confidence and nonsense samples are ignored', () {
    expect(service.addDistanceSample(20, 0.2, 0), isFalse);
    expect(service.addDistanceSample(-5, 0.9, 0), isFalse);
    expect(service.source, DistanceSource.profileDefault);
  });

  test('out of range for 5 s nudges and for 30 s pauses; back in range clears',
      () {
    service.addDistanceSample(10, 0.9, 0); // closer than 17 cm
    expect(service.inRange, isFalse);
    expect(service.advice(4000), DistanceAdvice.ok);
    expect(service.advice(5000), DistanceAdvice.nudge);
    expect(service.advice(29999), DistanceAdvice.nudge);
    expect(service.advice(30000), DistanceAdvice.pause);
    for (var t = 30000; t <= 40000; t += 100) {
      service.addDistanceSample(35, 0.9, t);
    }
    expect(service.inRange, isTrue);
    expect(service.advice(40000), DistanceAdvice.ok);
    service.useDefaultDistance();
    expect(service.source, DistanceSource.profileDefault);
    expect(service.distanceCm, 35.0);
  });

  test('GeometryChanged payload validates against the schema', () {
    service.addDistanceSample(30, 0.9, 0);
    final payload = service.geometryChangedPayload();
    expect(
        SpecSchemas.instance.validateEventPayload('GeometryChanged', payload),
        isEmpty);
    expect(payload['distanceSource'], 'measured');
    expect(payload['distanceCm'], 30.0);
  });
}
