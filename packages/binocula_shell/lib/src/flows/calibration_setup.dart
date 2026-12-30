/// The parent's calibration view, as rules without widgets (plan workstream
/// F, F1): what the settings card says about the current calibration, the
/// inputs F1's [CalibrationFlow] needs from the device geometry, the words
/// and progress of each wizard step, the bank-card outline the parent
/// drags, and how a finished flow changes the Core's device geometry.
///
/// F1 owns the measurements and the matrix; this file only arranges them
/// for a screen and ties the result back into the Core, which F1 cannot
/// import. The Flutter screen in the app draws exactly what these say.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f1_calibration/f1_calibration.dart';

import '../bootstrap.dart';

/// Brightness fraction offered when the device's profile names no target
/// (no known peak luminance): bright enough for the mask, below full drive
/// so the panel does not dim itself.
const double fallbackBrightnessFraction = 0.80;

/// What the settings card shows about the calibration in force.
final class CalibrationStatus {
  /// Creates the status from the capability's current record.
  CalibrationStatus(this.calibration);

  /// The record the `calibrationMatrix` capability currently serves.
  final DisplayCalibration calibration;

  /// False until the parent has run the wizard once on this device: the
  /// capability then serves F1's defaults (identity matrix, no screen check).
  bool get calibrated => calibration.calibratedAt.isNotEmpty;

  /// The glasses' catalogue name, or null before calibration.
  String? get glassesName => calibrated
      ? glassesCatalogue
          .where((g) => g.id == calibration.glassesModel)
          .map((g) => g.displayName)
          .firstOrNull
      : null;

  /// Measured crosstalk as a whole percentage.
  int get crosstalkPercent => (calibration.measuredCrosstalk * 100).round();

  /// True when the measured crosstalk is within F1's device gate (under 5
  /// percent); the card shows a warning otherwise.
  bool get crosstalkAcceptable => calibration.measuredCrosstalk < 0.05;

  /// One line for the card.
  String get summary {
    if (!calibrated) return 'Not calibrated yet';
    final name = glassesName ?? calibration.glassesModel;
    final size = calibration.measuredPxPerCm == null
        ? 'screen size confirmed'
        : 'screen size corrected';
    return '$name, $crosstalkPercent% crosstalk, $size';
  }
}

/// The inputs F1 needs, read from the Core's geometry for this device.
CalibrationInputs calibrationInputsFor(DeviceGeometry geometry) =>
    CalibrationInputs(
      deviceId: geometry.deviceId,
      platformPxPerCm: geometry.platformReportedPxPerCm ?? geometry.pxPerCm,
      defaultBrightnessFraction:
          geometry.brightnessTargetFraction ?? fallbackBrightnessFraction,
      targetDistanceCm: geometry.defaultDistanceCm,
    );

/// The wizard's words and progress for the flow's current step. The screen
/// asks this for every step so no copy lives in widgets.
final class CalibrationWizard {
  /// Wraps [flow].
  CalibrationWizard(this.flow);

  /// F1's state machine.
  final CalibrationFlow flow;

  /// Steps the progress bar counts (everything but `done`).
  static const int stepCount = 10;

  /// Progress through the wizard, 0 at the first step and 1 when done.
  double get progress => flow.step.index / stepCount;

  /// True on the first verification step, where F1 allows a skip.
  bool get canSkipVerification =>
      flow.step == CalibrationStep.verifyRedFilterGreen;

  /// The patch layout for a patch step, or null elsewhere.
  PatchStepInfo? get patch => flow.patchInfo;

  /// Short title of the current step.
  String get title => switch (flow.step) {
        CalibrationStep.chooseGlasses => 'Which glasses?',
        CalibrationStep.redFilterGreen ||
        CalibrationStep.redFilterBlue ||
        CalibrationStep.otherFilterRed =>
          'Look through the ${_filterWord(patch!.filter)} side',
        CalibrationStep.verifyRedFilterGreen ||
        CalibrationStep.verifyRedFilterBlue ||
        CalibrationStep.verifyOtherFilterRed =>
          'Check: ${_filterWord(patch!.filter)} side again',
        CalibrationStep.brightness => 'Brightness',
        CalibrationStep.screenSize => 'Screen size',
        CalibrationStep.distance => 'Viewing distance',
        CalibrationStep.done => 'All set',
      };

  /// What to do on the current step, one or two sentences.
  String get instruction => switch (flow.step) {
        CalibrationStep.chooseGlasses =>
          'Pick the glasses your child will wear. The first pair is the one in the box.',
        CalibrationStep.redFilterGreen ||
        CalibrationStep.redFilterBlue ||
        CalibrationStep.otherFilterRed =>
          'Close the other eye. Tap the faintest ${patch!.channel} square you can still see. '
              'If you see none, tap "None".',
        CalibrationStep.verifyRedFilterGreen ||
        CalibrationStep.verifyRedFilterBlue ||
        CalibrationStep.verifyOtherFilterRed =>
          'Same again with the correction on. Ideally no ${patch!.channel} square is visible.',
        CalibrationStep.brightness =>
          'Set the screen to the suggested brightness, or adjust it if the room is very bright or dark.',
        CalibrationStep.screenSize =>
          'Lay a bank card on the screen and drag the outline until it matches the card exactly.',
        CalibrationStep.distance =>
          'During therapy the screen should be about ${flow.inputs.targetDistanceCm.round()} cm from your child\'s eyes, '
              'a little more than a forearm.',
        CalibrationStep.done => 'Calibration saved.',
      };

  /// Warning shown after the first pass when the glasses leak too much:
  /// one wording when the matrix can still help, a firmer one when it
  /// cannot and the record carries no correction.
  String? get warning {
    if (flow.uncompensable) {
      return 'These glasses let far too much of the other colour through and '
          'cannot be corrected. Please use another pair.';
    }
    if (flow.glassesUnsuitable) {
      return 'These glasses let a lot of the other colour through. Therapy '
          'will work less well; try another pair if you have one.';
    }
    return null;
  }

  static String _filterWord(FilterColor f) => switch (f) {
        FilterColor.red => 'red',
        FilterColor.cyan => 'cyan',
        FilterColor.blue => 'blue',
      };
}

/// The outline the parent drags over a bank card (F1's screen-size step).
/// Starts at the platform's idea of the card's size; its width in pixels is
/// what [CalibrationFlow.submitScreenOutline] takes.
final class CardOutline {
  /// Starts the outline from the platform's density.
  CardOutline({required this.platformPxPerCm})
      : widthPx = platformPxPerCm * cardWidthCm;

  /// Pixels per centimetre the platform reports.
  final double platformPxPerCm;

  /// Current outline width in physical pixels.
  double widthPx;

  /// Height that keeps the card's aspect ratio.
  double get heightPx => widthPx * cardHeightCm / cardWidthCm;

  /// Narrowest width F1 would accept.
  double get minWidthPx => minPlausiblePxPerCm * cardWidthCm;

  /// Widest width F1 would accept.
  double get maxWidthPx => maxPlausiblePxPerCm * cardWidthCm;

  /// Grows or shrinks the outline by [deltaPx], within the plausible range.
  void resize(double deltaPx) {
    widthPx = (widthPx + deltaPx).clamp(minWidthPx, maxWidthPx);
  }

  /// How far the outline is from the platform's size, as a fraction.
  double get deviation =>
      (widthPx / cardWidthCm - platformPxPerCm).abs() / platformPxPerCm;

  /// Whether F1 will take the platform value as confirmed at this width.
  bool get confirmsPlatform => deviation <= confirmTolerance;
}

/// The device geometry after a finished calibration: an unknown device whose
/// size the parent corrected or confirmed is recomputed from the effective
/// density and marked confirmed (design D4); a known profile is left as it
/// is, since its numbers were measured, not reported. Returns null when
/// nothing changes.
DeviceGeometry? geometryAfterCalibration(
    AppRuntime runtime, ScreenCheckResult check) {
  final g = runtime.deviceGeometry;
  if (g.source == GeometrySource.knownProfile) return null;
  final d = runtime.config.device;
  final next = DeviceGeometry.computed(
    geometry: runtime.therapyGeometry,
    deviceId: g.deviceId,
    platform: g.platform,
    formFactor: g.formFactor,
    landscapePx: d.landscapePx,
    platformReportedPxPerCm: check.effectivePxPerCm,
    refreshHz: g.refreshHz,
    updatedAt: runtime.config.clock.now().toUtc().toIso8601String(),
    tier: g.tier,
    maxNits: g.maxNits,
    confirmed: true,
  );
  if (g.confirmedByUser && g.pxPerCm == next.pxPerCm) return null;
  return next;
}
