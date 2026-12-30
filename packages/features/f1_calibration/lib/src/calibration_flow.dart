/// The parent's calibration flow as a pure state machine, so the Flutter
/// screens stay thin: each step says what to show and what answer it takes,
/// and [CalibrationFlow.submit] moves on.
///
/// Steps, in order:
///
/// 1. `chooseGlasses`: pick a model from the catalogue.
/// 2. `redFilterGreen`, `redFilterBlue`: through the red filter, tap the
///    faintest green (then blue) patch still visible.
/// 3. `otherFilterRed`: through the other filter, tap the faintest red patch.
/// 4. `verifyRedFilterGreen`, `verifyRedFilterBlue`, `verifyOtherFilterRed`:
///    the same patches rendered through the derived matrix; what is still
///    visible is the residual crosstalk. The parent may skip verification.
/// 5. `brightness`: accept or adjust the brightness fraction.
/// 6. `screenSize`: match the outline to a bank card.
/// 7. `distance`: acknowledge the viewing-distance illustration.
/// 8. `done`: the [DisplayCalibration] is available in [result].
///
/// The flow never touches storage or the bus; the feature does that when the
/// flow completes.
library;

import 'package:binocula_kit/binocula_kit.dart';

import 'crosstalk.dart';
import 'glasses.dart';
import 'screen_check.dart';

/// The steps.
enum CalibrationStep {
  /// Pick the glasses model.
  chooseGlasses,

  /// Red filter, green patches.
  redFilterGreen,

  /// Red filter, blue patches.
  redFilterBlue,

  /// Other filter, red patches.
  otherFilterRed,

  /// Verification: red filter, green patches, compensated.
  verifyRedFilterGreen,

  /// Verification: red filter, blue patches, compensated.
  verifyRedFilterBlue,

  /// Verification: other filter, red patches, compensated.
  verifyOtherFilterRed,

  /// Brightness fraction.
  brightness,

  /// Bank-card screen-size check.
  screenSize,

  /// Viewing-distance illustration.
  distance,

  /// Finished.
  done,
}

/// Which channel a patch step shows and through which filter.
final class PatchStepInfo {
  /// Creates the info.
  const PatchStepInfo(
      {required this.filter, required this.channel, required this.compensated});

  /// The filter the parent looks through.
  final FilterColor filter;

  /// `red`, `green` or `blue`: the patch channel.
  final String channel;

  /// True in verification steps: render the patches through the matrix.
  final bool compensated;
}

/// Inputs the app must supply before the flow starts.
final class CalibrationInputs {
  /// Creates the inputs.
  const CalibrationInputs({
    required this.deviceId,
    required this.platformPxPerCm,
    required this.defaultBrightnessFraction,
    required this.targetDistanceCm,
  });

  /// Device identifier for the record.
  final String deviceId;

  /// Platform-reported pixels per centimetre.
  final double platformPxPerCm;

  /// The Core's brightness target for this device (from its geometry).
  final double defaultBrightnessFraction;

  /// Default viewing distance to illustrate.
  final double targetDistanceCm;
}

/// Lowest brightness fraction the parent may choose.
const double minBrightnessFraction = 0.10;

/// The state machine.
final class CalibrationFlow {
  /// Starts a flow. [now] stamps the result.
  CalibrationFlow(this.inputs, {required String Function() now}) : _now = now;

  /// Inputs from the app.
  final CalibrationInputs inputs;

  final String Function() _now;
  CalibrationStep _step = CalibrationStep.chooseGlasses;
  GlassesModel? _glasses;
  int? _greenThroughRed;
  int? _blueThroughRed;
  int? _redThroughOther;
  int? _vGreen;
  int? _vBlue;
  int? _vRed;
  bool _verified = false;
  CrosstalkMeasurement? _measurement;
  Matrix3? _matrix;
  double? _brightness;
  ScreenCheckResult? _screen;
  DisplayCalibration? _result;

  /// Current step.
  CalibrationStep get step => _step;

  /// Glasses chosen so far.
  GlassesModel? get glasses => _glasses;

  /// Leaks measured in the first pass (after `otherFilterRed`).
  CrosstalkMeasurement? get measurement => _measurement;

  /// The compensation matrix (after `otherFilterRed`).
  Matrix3? get matrix => _matrix;

  /// Residual leaks measured in verification, or null if skipped.
  CrosstalkMeasurement? get residual => _verified
      ? CrosstalkMeasurement(
          greenThroughRed: leakFromThreshold(_vGreen),
          blueThroughRed: leakFromThreshold(_vBlue),
          redThroughOther: leakFromThreshold(_vRed),
        )
      : null;

  /// The screen check outcome (after `screenSize`).
  ScreenCheckResult? get screenCheck => _screen;

  /// The finished record (at `done`).
  DisplayCalibration? get result => _result;

  /// True if the first-pass leaks exceed [unsuitableLeak]; the screen should
  /// warn and offer other glasses, but may continue.
  bool get glassesUnsuitable => _measurement?.unsuitable ?? false;

  /// True if the first-pass leaks were too large for any matrix; the
  /// record then carries the identity and the glasses must be changed.
  bool get uncompensable => _measurement != null && !_measurement!.compensable;

  /// Patch information for a patch step, else null.
  PatchStepInfo? get patchInfo {
    final g = _glasses;
    if (g == null) return null;
    return switch (_step) {
      CalibrationStep.redFilterGreen => const PatchStepInfo(
          filter: FilterColor.red, channel: 'green', compensated: false),
      CalibrationStep.redFilterBlue => const PatchStepInfo(
          filter: FilterColor.red, channel: 'blue', compensated: false),
      CalibrationStep.otherFilterRed => PatchStepInfo(
          filter: g.otherFilter, channel: 'red', compensated: false),
      CalibrationStep.verifyRedFilterGreen => const PatchStepInfo(
          filter: FilterColor.red, channel: 'green', compensated: true),
      CalibrationStep.verifyRedFilterBlue => const PatchStepInfo(
          filter: FilterColor.red, channel: 'blue', compensated: true),
      CalibrationStep.verifyOtherFilterRed =>
        PatchStepInfo(filter: g.otherFilter, channel: 'red', compensated: true),
      _ => null,
    };
  }

  /// The display colours of the patches for the current patch step, after
  /// compensation when the step is a verification step, so the screen can
  /// draw exactly what the matrix will do. Each entry is `[r, g, b]`.
  List<List<double>> patchColors() {
    final info = patchInfo;
    if (info == null) throw StateError('not a patch step: $_step');
    final idx = switch (info.channel) {
      'red' => 0,
      'green' => 1,
      _ => 2,
    };
    return patchLevels.map((v) {
      final rgb = <double>[0, 0, 0];
      rgb[idx] = v;
      if (!info.compensated) return rgb;
      return clampRgb(applyMatrix3(_matrix!, rgb));
    }).toList();
  }

  /// Chooses the glasses (step `chooseGlasses`).
  void chooseGlasses(String glassesId) {
    _require(CalibrationStep.chooseGlasses);
    _glasses = glassesById(glassesId);
    _step = CalibrationStep.redFilterGreen;
  }

  /// Answers a patch step: the index of the faintest visible patch in
  /// [patchLevels], or null if none was visible.
  void submitPatch(int? faintestVisibleIndex) {
    final i = faintestVisibleIndex;
    if (i != null && (i < 0 || i >= patchLevels.length)) {
      throw RangeError.index(i, patchLevels);
    }
    switch (_step) {
      case CalibrationStep.redFilterGreen:
        _greenThroughRed = i;
        _step = CalibrationStep.redFilterBlue;
      case CalibrationStep.redFilterBlue:
        _blueThroughRed = i;
        _step = CalibrationStep.otherFilterRed;
      case CalibrationStep.otherFilterRed:
        _redThroughOther = i;
        _measurement = CrosstalkMeasurement(
          greenThroughRed: leakFromThreshold(_greenThroughRed),
          blueThroughRed: leakFromThreshold(_blueThroughRed),
          redThroughOther: leakFromThreshold(_redThroughOther),
        );
        // Leaks too large for a matrix leave the identity in place: the
        // verification steps then show the raw patches, [glassesUnsuitable]
        // is true, and the record's `measuredCrosstalk` says how bad it is.
        // The parent is told to change glasses; the flow never throws here.
        _matrix = _measurement!.compensable
            ? _measurement!.compensationMatrix()
            : identityMatrix3;
        _step = CalibrationStep.verifyRedFilterGreen;
      case CalibrationStep.verifyRedFilterGreen:
        _vGreen = i;
        _step = CalibrationStep.verifyRedFilterBlue;
      case CalibrationStep.verifyRedFilterBlue:
        _vBlue = i;
        _step = CalibrationStep.verifyOtherFilterRed;
      case CalibrationStep.verifyOtherFilterRed:
        _vRed = i;
        _verified = true;
        _step = CalibrationStep.brightness;
      default:
        throw StateError('not a patch step: $_step');
    }
  }

  /// Skips the three verification steps (allowed at `verifyRedFilterGreen`).
  void skipVerification() {
    _require(CalibrationStep.verifyRedFilterGreen);
    _verified = false;
    _step = CalibrationStep.brightness;
  }

  /// Chooses the brightness fraction, clamped to
  /// `[minBrightnessFraction, 1]`. Null keeps the Core's target.
  void submitBrightness(double? fraction) {
    _require(CalibrationStep.brightness);
    _brightness = fraction?.clamp(minBrightnessFraction, 1.0);
    _step = CalibrationStep.screenSize;
  }

  /// Submits the card outline width (step `screenSize`). Throws
  /// [ArgumentError] on an implausible width; the step stays.
  void submitScreenOutline(double outlineWidthPx) {
    _require(CalibrationStep.screenSize);
    _screen = evaluateScreenCheck(
        outlineWidthPx: outlineWidthPx,
        platformPxPerCm: inputs.platformPxPerCm);
    _step = CalibrationStep.distance;
  }

  /// Acknowledges the distance illustration and finishes.
  void acknowledgeDistance() {
    _require(CalibrationStep.distance);
    final g = _glasses!;
    final residual = this.residual;
    _result = DisplayCalibration(
      deviceId: inputs.deviceId,
      glassesModel: g.id,
      leftFilter: g.leftFilter,
      rightFilter: g.rightFilter,
      crosstalkMatrix: _matrix!,
      measuredCrosstalk: (residual ?? _measurement!).maxLeak.clamp(0.0, 1.0),
      brightnessFraction: _brightness,
      screenSizeConfirmed: true,
      measuredPxPerCm: _screen!.overridePxPerCm,
      calibratedAt: _now(),
    );
    _step = CalibrationStep.done;
  }

  void _require(CalibrationStep expected) {
    if (_step != expected) throw StateError('expected $expected but at $_step');
  }
}
