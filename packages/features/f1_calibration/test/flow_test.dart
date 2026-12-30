/// The parent flow: step order, patch colours, verification and skipping,
/// brightness clamping, the screen check, unsuitable glasses, and the
/// finished record including schema validity of the published payload.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f1_calibration/f1_calibration.dart';
import 'package:test/test.dart';

import 'helpers.dart';

CalibrationFlow newFlow({double platformPxPerCm = 180.0}) => CalibrationFlow(
      CalibrationInputs(
          deviceId: 'dev_1',
          platformPxPerCm: platformPxPerCm,
          defaultBrightnessFraction: 0.24,
          targetDistanceCm: 35),
      now: () => '2027-01-12T15:00:00.000Z',
    );

/// Drives the three measurement steps with the answers a pair of glasses
/// with the given leaks would produce.
void answerLeaks(CalibrationFlow f,
    {required double green, required double blue, required double red}) {
  f.submitPatch(thresholdFromLeak(green));
  f.submitPatch(thresholdFromLeak(blue));
  f.submitPatch(thresholdFromLeak(red));
}

void main() {
  test('steps run in order and produce a record', () {
    final f = newFlow();
    expect(f.step, CalibrationStep.chooseGlasses);
    expect(f.patchInfo, isNull);
    f.chooseGlasses('red_cyan_standard');
    expect(f.step, CalibrationStep.redFilterGreen);
    expect(f.patchInfo!.filter, FilterColor.red);
    expect(f.patchInfo!.channel, 'green');
    expect(f.patchColors()[3], [0, patchLevels[3], 0]);
    answerLeaks(f, green: 0.05, blue: 0.02, red: 0.08);
    expect(f.step, CalibrationStep.verifyRedFilterGreen);
    expect(f.matrix, isNotNull);
    expect(f.glassesUnsuitable, isFalse);
    // Verification patches are compensated: a green patch now carries a
    // negative red that clamps to zero and a slightly boosted green.
    final verifyColors = f.patchColors();
    expect(verifyColors.last[0], 0);
    expect(verifyColors.last[1], greaterThan(1 - 1e-9));
    // Residual: nothing visible through either filter any more.
    f.submitPatch(null);
    f.submitPatch(null);
    expect(f.patchInfo!.filter, FilterColor.cyan);
    f.submitPatch(null);
    expect(f.residual!.maxLeak, 0);
    expect(f.step, CalibrationStep.brightness);
    f.submitBrightness(0.3);
    expect(f.step, CalibrationStep.screenSize);
    f.submitScreenOutline(initialOutlineWidthPx(180.0));
    expect(f.screenCheck!.platformConfirmed, isTrue);
    expect(f.step, CalibrationStep.distance);
    f.acknowledgeDistance();
    expect(f.step, CalibrationStep.done);
    final r = f.result!;
    expect(r.glassesModel, 'red_cyan_standard');
    expect(r.leftFilter, FilterColor.red);
    expect(r.rightFilter, FilterColor.cyan);
    expect(r.measuredCrosstalk, 0, reason: 'verification pass governs');
    expect(r.brightnessFraction, 0.3);
    expect(r.screenSizeConfirmed, isTrue);
    expect(r.measuredPxPerCm, isNull);
    expect(r.calibratedAt, '2027-01-12T15:00:00.000Z');
    expect(r.isMeasured, isTrue);
    expect(DisplayCalibration.fromJson(r.toJson()).toJson(), r.toJson());
  });

  test('skipping verification reports the first-pass leak', () {
    final f = newFlow()..chooseGlasses('cyan_red_standard');
    expect(f.glasses!.redEye, 'right');
    answerLeaks(f, green: 0.05, blue: 0.02, red: 0.08);
    f.skipVerification();
    expect(f.residual, isNull);
    f.submitBrightness(null);
    f.submitScreenOutline(initialOutlineWidthPx(180.0));
    f.acknowledgeDistance();
    final r = f.result!;
    expect(r.measuredCrosstalk, closeTo(f.measurement!.maxLeak, 1e-12));
    expect(r.measuredCrosstalk, greaterThan(0.05));
    expect(r.brightnessFraction, isNull);
    expect(r.leftFilter, FilterColor.cyan);
  });

  test('unsuitable glasses are flagged but the flow may continue', () {
    final f = newFlow()..chooseGlasses('red_blue_paper');
    answerLeaks(f, green: 0.35, blue: 0.0, red: 0.02);
    expect(f.glassesUnsuitable, isTrue);
    expect(f.step, CalibrationStep.verifyRedFilterGreen);
  });

  test('leaks too large for a matrix keep the identity and still continue', () {
    final f = newFlow()..chooseGlasses('red_cyan_standard');
    // Near-faintest patches visible through both filters: each leak reads
    // as total, a product above one, which no subtraction can undo.
    f.submitPatch(1);
    f.submitPatch(1);
    f.submitPatch(1);
    expect(f.uncompensable, isTrue);
    expect(f.glassesUnsuitable, isTrue);
    expect(f.matrix, identityMatrix3);
    expect(f.step, CalibrationStep.verifyRedFilterGreen);
    expect(f.patchColors().first, [0.0, patchLevels.first, 0.0],
        reason: 'verification shows raw patches');
    f.skipVerification();
    f.submitBrightness(null);
    f.submitScreenOutline(160.0 * cardWidthCm);
    f.acknowledgeDistance();
    expect(f.result!.measuredCrosstalk, 1.0);
    expect(f.result!.crosstalkMatrix, identityMatrix3);
  });

  test('brightness is clamped and the screen check corrects a wrong density',
      () {
    final f = newFlow(platformPxPerCm: 200.0)
      ..chooseGlasses('red_cyan_standard');
    answerLeaks(f, green: 0.0, blue: 0.0, red: 0.0);
    f.skipVerification();
    f.submitBrightness(0.02);
    // Card measured at 170 px/cm against a platform report of 200: 15 percent off.
    expect(() => f.submitScreenOutline(1.0), throwsArgumentError);
    expect(f.step, CalibrationStep.screenSize);
    f.submitScreenOutline(170.0 * cardWidthCm);
    expect(f.screenCheck!.platformConfirmed, isFalse);
    expect(f.screenCheck!.deviation, closeTo(0.15, 1e-9));
    f.acknowledgeDistance();
    expect(f.result!.brightnessFraction, minBrightnessFraction);
    expect(f.result!.measuredPxPerCm, closeTo(170.0, 1e-9));
    expect(f.result!.crosstalkMatrix, identityMatrix3);
  });

  test('wrong-step calls throw and bad indices are rejected', () {
    final f = newFlow();
    expect(() => f.submitPatch(0), throwsStateError);
    expect(() => f.submitBrightness(0.5), throwsStateError);
    expect(f.patchColors, throwsStateError);
    f.chooseGlasses('red_cyan_standard');
    expect(() => f.submitPatch(99), throwsRangeError);
    expect(() => f.chooseGlasses('red_cyan_standard'), throwsStateError);
    expect(() => newFlow().chooseGlasses('nope'), throwsArgumentError);
  });

  test(
      'the CalibrationUpdated payload built from a record validates against the schema',
      () {
    final f = newFlow()..chooseGlasses('red_cyan_standard');
    answerLeaks(f, green: 0.05, blue: 0.02, red: 0.08);
    f.skipVerification();
    f.submitBrightness(0.3);
    f.submitScreenOutline(initialOutlineWidthPx(180.0));
    f.acknowledgeDistance();
    final r = f.result!;
    final event = CalibrationUpdatedEvent(
      deviceId: r.deviceId,
      glassesModel: r.glassesModel,
      crosstalkMatrix: r.crosstalkMatrix,
      measuredCrosstalk: r.measuredCrosstalk,
      brightnessFraction: r.brightnessFraction,
      screenSizeConfirmed: r.screenSizeConfirmed,
    );
    expect(validateEvent('CalibrationUpdated', event.toJson()), isEmpty);
    expect(CalibrationUpdatedEvent.fromJson(event.toJson()).toJson(),
        event.toJson());
  });

  test('screen check constants and plausibility bounds', () {
    expect(initialOutlineWidthPx(180.0), closeTo(1540.8, 1e-9));
    expect(() => evaluateScreenCheck(outlineWidthPx: 10, platformPxPerCm: 180),
        throwsArgumentError);
    expect(
        () => evaluateScreenCheck(outlineWidthPx: 50000, platformPxPerCm: 180),
        throwsArgumentError);
    final ok = evaluateScreenCheck(
        outlineWidthPx: 184 * cardWidthCm, platformPxPerCm: 180);
    expect(ok.platformConfirmed, isTrue);
    expect(ok.effectivePxPerCm, 180);
    expect(ok.overridePxPerCm, isNull);
  });

  test('glasses catalogue is consistent', () {
    expect(glassesCatalogue.map((g) => g.id).toSet().length,
        glassesCatalogue.length);
    for (final g in glassesCatalogue) {
      expect([g.leftFilter, g.rightFilter], contains(FilterColor.red));
      expect(g.otherFilter, isNot(FilterColor.red));
    }
  });
}
