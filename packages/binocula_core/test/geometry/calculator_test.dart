/// The Dart geometry calculator must reproduce every number of every
/// generated profile in `Specs/devices/display_profiles.json` (ADR 0003).
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

void main() {
  final geometry =
      TherapyGeometry.fromJson(readJson('Specs/devices/therapy_geometry.json'));
  final profilesJson = readJson('Specs/devices/display_profiles.json');
  final profiles = DisplayProfiles.fromJson(profilesJson);

  test('geometry version matches the generated file', () {
    expect(profiles.geometryVersion, geometry.version);
    expect(profiles.all.length, 30);
  });

  for (final p in profiles.all) {
    test('reproduces profile ${p.id}', () {
      final n = computeDeviceNumbers(
        geometry: geometry,
        formFactor: p.formFactor,
        landscapePx: p.landscapePx,
        diagonalInches: p.diagonalInches,
      );
      final physical = p.json['physical']! as Map<String, Object?>;
      final viewing = p.json['viewing']! as Map<String, Object?>;
      final render = p.json['renderPxAtDefault']! as Map<String, Object?>;
      expect(roundTo(n.ppi!, 1), physical['ppi']);
      expect(roundTo(n.pxPerCm, 2), physical['pxPerCm']);
      expect(roundTo(n.widthCm, 2), physical['widthCm']);
      expect(roundTo(n.heightCm, 2), physical['heightCm']);
      expect(n.landscapePx, physical['landscapePx']);
      expect(n.defaultDistanceCm, viewing['defaultDistanceCm']);
      expect(n.toleranceDistanceCm, viewing['toleranceDistanceCm']);
      expect([
        roundTo(n.allowedDistanceCm[0], 1),
        roundTo(n.allowedDistanceCm[1], 1)
      ], viewing['allowedDistanceCm']);
      expect(roundTo(n.pxPerDegAtDefault, 2), viewing['pxPerDegAtDefault']);
      expect(roundTo(n.horizontalFieldDeg, 1),
          viewing['horizontalFieldDegAtDefault']);
      expect(
          roundTo(n.verticalFieldDeg, 1), viewing['verticalFieldDegAtDefault']);
      expect(roundTo(n.maskFeaturePx, 1), render['maskFeaturePx']);
      expect(roundTo(n.maskSoftEdgePx, 1), render['maskSoftEdgePx']);
      expect(n.maskFeatureCountEstimate, render['maskFeatureCountEstimate']);
      expect(roundTo(n.blurRadiusPx, 1), render['blurRadiusPx']);
      expect(roundTo(n.blurSigmaPx, 1), render['blurSigmaPx']);
      expect(n.therapyAllowed, p.therapyAllowed);
      expect(n.therapyBlockedReasons, p.therapyBlockedReasons);
      final b = p.json['brightness'];
      if (b is Map<String, Object?>) {
        final maxNits = (b['deviceMaxNits']! as num).toDouble();
        expect(roundTo(brightnessFraction(geometry.targetNits, maxNits), 3),
            b['targetFraction']);
        expect(roundTo(brightnessFraction(geometry.minNits, maxNits), 3),
            b['minFraction']);
        expect(roundTo(brightnessFraction(geometry.maxNits, maxNits), 3),
            b['maxFraction']);
      }
      expect(p.targetFps,
          p.tier == 1 ? geometry.tier1TargetFps : geometry.tier2LockedFps);
    });
  }

  test('worked example from the README: iPhone 12', () {
    final p = profiles.byId('iphone_12')!;
    expect(p.pxPerDegAtDefault, closeTo(109.97, 0.01));
    expect(p.allowedDistanceCm, [17.0, 44.4]);
    expect(p.therapyAllowed, isTrue);
  });

  test(
      'DeviceGeometry from a profile and from a computation validate against the schema',
      () {
    final known = DeviceGeometry.fromProfile(profiles.byId('pixel_6a')!,
        deviceId: 'dev_1',
        geometryVersion: geometry.version,
        updatedAt: '2027-01-12T16:00:00.000Z',
        platformReportedPxPerCm: 160.0);
    expect(
        SpecSchemas.instance
            .validate('device_geometry.schema.json', known.toJson()),
        isEmpty);
    expect(known.source, GeometrySource.knownProfile);
    expect(known.confirmedByUser, isTrue);

    // Same pixels and density as the iPhone 12, reported by the platform.
    final unknown = DeviceGeometry.computed(
      geometry: geometry,
      deviceId: 'dev_2',
      platform: 'ios',
      formFactor: 'phone',
      landscapePx: [2532, 1170],
      platformReportedPxPerCm: 180.0,
      refreshHz: 60,
      updatedAt: '2027-01-12T16:00:00.000Z',
      maxNits: 625,
    );
    expect(
        SpecSchemas.instance
            .validate('device_geometry.schema.json', unknown.toJson()),
        isEmpty);
    expect(unknown.source, GeometrySource.computedUnconfirmed);
    expect(unknown.confirmedByUser, isFalse);
    expect(unknown.therapyAllowed, isTrue);
    expect(unknown.allowedDistanceCm[0], closeTo(17.0, 0.1));
    expect(unknown.allowedDistanceCm[1], closeTo(44.4, 0.1));
    expect(unknown.brightnessTargetFraction, 0.24);
    final roundTrip = DeviceGeometry.fromJson(unknown.toJson());
    expect(roundTrip.toJson(), unknown.toJson());

    // A tiny phone is refused with reasons in plain words.
    final tiny = DeviceGeometry.computed(
      geometry: geometry,
      deviceId: 'dev_3',
      platform: 'android',
      formFactor: 'phone',
      landscapePx: [1280, 720],
      platformReportedPxPerCm: 130.0,
      refreshHz: 60,
      updatedAt: '2027-01-12T16:00:00.000Z',
    );
    expect(tiny.therapyAllowed, isFalse);
    expect(tiny.therapyBlockedReasons.first, startsWith('diagonal'));
    expect(
        SpecSchemas.instance
            .validate('device_geometry.schema.json', tiny.toJson()),
        isEmpty);
  });
}
