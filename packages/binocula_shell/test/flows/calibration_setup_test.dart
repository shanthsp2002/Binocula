/// Tests for the calibration view's rules: the status card, the inputs from
/// geometry, the wizard's words, the card outline and the geometry update.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:f1_calibration/f1_calibration.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  final now = DateTime.utc(2027, 1, 12, 9);

  CalibrationFlow flowFor(DeviceGeometry g) =>
      CalibrationFlow(calibrationInputsFor(g),
          now: () => '2027-01-12T09:00:00.000Z');

  /// Runs the first pass with the given faintest-visible indices.
  void firstPass(CalibrationFlow f,
      {int green = 7, int blue = 9, int red = 8}) {
    f.chooseGlasses('red_cyan_standard');
    f.submitPatch(green);
    f.submitPatch(blue);
    f.submitPatch(red);
  }

  group('CalibrationStatus', () {
    test('defaults read as not calibrated', () {
      final s = CalibrationStatus(DisplayCalibration.defaults('dev'));
      expect(s.calibrated, isFalse);
      expect(s.glassesName, isNull);
      expect(s.summary, 'Not calibrated yet');
    });

    test('a record names the glasses, the crosstalk and the size outcome', () {
      final s = CalibrationStatus(const DisplayCalibration(
        deviceId: 'dev',
        glassesModel: 'red_blue_paper',
        leftFilter: FilterColor.red,
        rightFilter: FilterColor.blue,
        crosstalkMatrix: identityMatrix3,
        measuredCrosstalk: 0.074,
        brightnessFraction: null,
        screenSizeConfirmed: true,
        measuredPxPerCm: 150,
        calibratedAt: '2027-01-12T09:00:00.000Z',
      ));
      expect(s.calibrated, isTrue);
      expect(s.crosstalkPercent, 7);
      expect(s.crosstalkAcceptable, isFalse);
      expect(s.summary,
          'Red (left) and blue (right), paper, 7% crosstalk, screen size corrected');
    });
  });

  group('inputs from geometry', () {
    test('known profile: its density, brightness target and distance',
        () async {
      final rt = await Bootstrap.start(testConfig(clock: FakeClock(wall: now)));
      final g = rt.deviceGeometry;
      final i = calibrationInputsFor(g);
      expect(i.deviceId, g.deviceId);
      expect(i.platformPxPerCm, g.platformReportedPxPerCm);
      expect(i.defaultBrightnessFraction, g.brightnessTargetFraction);
      expect(i.targetDistanceCm, g.defaultDistanceCm);
      await rt.shutdown();
    });

    test('unknown device without a peak luminance: the fallback brightness',
        () async {
      final rt = await Bootstrap.start(testConfig(
          clock: FakeClock(wall: now),
          device: unknownPhone,
          validation: ValidationMode.permissive));
      expect(rt.deviceGeometry.brightnessTargetFraction, isNull);
      expect(calibrationInputsFor(rt.deviceGeometry).defaultBrightnessFraction,
          fallbackBrightnessFraction);
      await rt.shutdown();
    });
  });

  group('CalibrationWizard', () {
    test('words follow the step and the filter; progress reaches one',
        () async {
      final rt = await Bootstrap.start(testConfig(clock: FakeClock(wall: now)));
      final f = flowFor(rt.deviceGeometry);
      final w = CalibrationWizard(f);
      expect(w.progress, 0);
      expect(w.title, 'Which glasses?');
      expect(w.canSkipVerification, isFalse);
      f.chooseGlasses('red_cyan_standard');
      expect(w.title, 'Look through the red side');
      expect(w.instruction, contains('faintest green square'));
      f.submitPatch(7);
      expect(w.instruction, contains('faintest blue square'));
      f.submitPatch(9);
      expect(w.title, 'Look through the cyan side');
      f.submitPatch(8);
      expect(w.canSkipVerification, isTrue);
      expect(w.title, 'Check: red side again');
      expect(w.warning, isNull);
      f.skipVerification();
      expect(w.title, 'Brightness');
      f.submitBrightness(null);
      expect(w.title, 'Screen size');
      f.submitScreenOutline(rt.deviceGeometry.pxPerCm * cardWidthCm);
      expect(w.instruction,
          contains('${rt.deviceGeometry.defaultDistanceCm.round()} cm'));
      f.acknowledgeDistance();
      expect(w.progress, 1);
      expect(w.title, 'All set');
      await rt.shutdown();
    });

    test('leaky glasses raise the warning after the first pass', () async {
      final rt = await Bootstrap.start(testConfig(clock: FakeClock(wall: now)));
      final f = flowFor(rt.deviceGeometry);
      firstPass(f, green: 3, blue: 5, red: 2);
      expect(f.glassesUnsuitable, isTrue);
      expect(f.uncompensable, isFalse);
      expect(CalibrationWizard(f).warning, contains('another pair'));

      final g = flowFor(rt.deviceGeometry);
      firstPass(g, green: 1, blue: 1, red: 1);
      expect(g.uncompensable, isTrue);
      expect(CalibrationWizard(g).warning, contains('cannot be corrected'));
      await rt.shutdown();
    });
  });

  group('CardOutline', () {
    test(
        'starts at the platform size, resizes within bounds, confirms within tolerance',
        () {
      final o = CardOutline(platformPxPerCm: 160);
      expect(o.widthPx, closeTo(160 * cardWidthCm, 1e-9));
      expect(o.heightPx / o.widthPx, closeTo(cardHeightCm / cardWidthCm, 1e-9));
      expect(o.confirmsPlatform, isTrue);
      o.resize(20);
      expect(o.confirmsPlatform, isTrue, reason: '20 px on 1370 is 1.5%');
      o.resize(60);
      expect(o.confirmsPlatform, isFalse);
      o.resize(-1e9);
      expect(o.widthPx, o.minWidthPx);
      o.resize(1e9);
      expect(o.widthPx, o.maxWidthPx);
    });
  });

  group('geometryAfterCalibration', () {
    test('a known profile is left alone', () async {
      final rt = await Bootstrap.start(testConfig(clock: FakeClock(wall: now)));
      final check = evaluateScreenCheck(
          outlineWidthPx: 150 * cardWidthCm,
          platformPxPerCm: rt.deviceGeometry.pxPerCm);
      expect(geometryAfterCalibration(rt, check), isNull);
      await rt.shutdown();
    });

    test(
        'an unknown device is recomputed from the measured density and confirmed',
        () async {
      final rt = await Bootstrap.start(testConfig(
          clock: FakeClock(wall: now),
          device: unknownPhone,
          validation: ValidationMode.permissive));
      final before = rt.deviceGeometry;
      expect(before.source, GeometrySource.computedUnconfirmed);
      final check = evaluateScreenCheck(
          outlineWidthPx: 150 * cardWidthCm, platformPxPerCm: before.pxPerCm);
      expect(check.platformConfirmed, isFalse);
      final after = geometryAfterCalibration(rt, check)!;
      expect(after.source, GeometrySource.computedConfirmed);
      expect(after.confirmedByUser, isTrue);
      expect(after.pxPerCm, 150);
      expect(after.widthCm, greaterThan(before.widthCm),
          reason: 'fewer pixels per cm means a larger screen');
      expect(after.geometryVersion, before.geometryVersion);

      rt.confirmGeometry(after);
      // A second run that agrees with the stored density changes nothing.
      final again = evaluateScreenCheck(
          outlineWidthPx: 150 * cardWidthCm, platformPxPerCm: 150);
      expect(geometryAfterCalibration(rt, again), isNull);
      await rt.shutdown();
    });

    test('an unknown device confirmed at the platform value keeps it',
        () async {
      final rt = await Bootstrap.start(testConfig(
          clock: FakeClock(wall: now),
          device: unknownPhone,
          validation: ValidationMode.permissive));
      final check = evaluateScreenCheck(
          outlineWidthPx: 161 * cardWidthCm, platformPxPerCm: 160);
      expect(check.platformConfirmed, isTrue);
      final after = geometryAfterCalibration(rt, check)!;
      expect(after.pxPerCm, 160);
      expect(after.confirmedByUser, isTrue);
      await rt.shutdown();
    });
  });
}
