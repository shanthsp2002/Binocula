/// Builds the parameter set sent to the native engine
/// (`engine_params.schema.json`, RENDER.md).
///
/// The Core never sends anything else to the engine's `setParams`; the
/// builder is the one place that knows the JSON shape, and its output is
/// validated against the schema in tests.
library;

/// Which anaglyph filter sits in front of the amblyopic eye.
///
/// [leftFilter] and [rightFilter] come from the glasses model in
/// `therapy_geometry.json` (`red` and `cyan` or `blue`). Blue glasses still
/// use the cyan channels (green and blue) of the encoder.
String amblyopicChannelFor(
    {required String amblyopicEye,
    required String leftFilter,
    required String rightFilter}) {
  final filter = amblyopicEye == 'left' ? leftFilter : rightFilter;
  return filter == 'red' ? 'red' : 'cyan';
}

/// Encoder settings.
sealed class EncoderParams {
  const EncoderParams();

  /// Parses an `encoder` object. Throws [FormatException] for an unknown
  /// type or a missing field.
  factory EncoderParams.fromJson(Map<String, Object?> j) {
    switch (j['type']) {
      case 'anaglyph':
        final m = j['calibrationMatrix'];
        return AnaglyphParams(
          amblyopicChannel: j['amblyopicChannel']! as String,
          calibrationMatrix: m == null
              ? AnaglyphParams.identityMatrix
              : (m as List).map((e) => (e as num).toDouble()).toList(),
        );
      case 'splitStereo':
        final lens = j['lensDistortion'];
        if (j['ipdPx'] is! num || lens is! List || lens.length != 2) {
          throw const FormatException('splitStereo needs ipdPx and [k1, k2]');
        }
        return SplitStereoParams(
          ipdPx: (j['ipdPx']! as num).toDouble(),
          lensDistortion: lens.map((e) => (e as num).toDouble()).toList(),
        );
      default:
        throw FormatException('unknown encoder type ${j['type']}');
    }
  }

  /// JSON form of the `encoder` object.
  Map<String, Object?> toJson();
}

/// Anaglyph encoder (Core default).
final class AnaglyphParams extends EncoderParams {
  /// Creates anaglyph settings with an optional crosstalk matrix.
  const AnaglyphParams(
      {required this.amblyopicChannel,
      this.calibrationMatrix = identityMatrix});

  /// Row-major identity.
  static const List<double> identityMatrix = [1, 0, 0, 0, 1, 0, 0, 0, 1];

  /// `red` or `cyan`.
  final String amblyopicChannel;

  /// Row-major 3x3 crosstalk compensation (feature F1), identity by default.
  final List<double> calibrationMatrix;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'anaglyph',
        'amblyopicChannel': amblyopicChannel,
        'calibrationMatrix': calibrationMatrix,
      };
}

/// Side-by-side encoder (feature F8).
final class SplitStereoParams extends EncoderParams {
  /// Creates split-stereo settings.
  const SplitStereoParams(
      {required this.ipdPx, this.lensDistortion = const [0, 0]});

  /// Interpupillary distance in pixels.
  final double ipdPx;

  /// `[k1, k2]` Brown-Conrady coefficients.
  final List<double> lensDistortion;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'splitStereo',
        'ipdPx': ipdPx,
        'lensDistortion': lensDistortion,
      };
}

/// Fixation blur stage parameters in pixels.
final class BlurStageParams {
  /// Creates blur parameters.
  const BlurStageParams({
    required this.enabled,
    required this.centerX,
    required this.centerY,
    required this.radiusPx,
    required this.sigmaPx,
    required this.featherPx,
    this.budgetMs = 2.0,
  });

  /// Whether the stage runs.
  final bool enabled;

  /// Normalised gaze x.
  final double centerX;

  /// Normalised gaze y.
  final double centerY;

  /// Disc radius.
  final double radiusPx;

  /// Gaussian sigma.
  final double sigmaPx;

  /// Feather width.
  final double featherPx;

  /// GPU budget.
  final double budgetMs;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'enabled': enabled,
        'center': {'x': centerX.clamp(0.0, 1.0), 'y': centerY.clamp(0.0, 1.0)},
        'radiusPx': radiusPx,
        'sigmaPx': sigmaPx,
        'featherPx': featherPx,
        'budgetMs': budgetMs,
      };
}

/// The full parameter set.
final class EngineParams {
  /// Creates a parameter set.
  const EngineParams({
    required this.amblyopicEye,
    required this.fellowContrastPercent,
    required this.meanLuminanceWindowFrames,
    required this.maskTextureId,
    required this.previousMaskTextureId,
    required this.maskWidthPx,
    required this.maskHeightPx,
    required this.crossFade,
    required this.encoder,
    required this.targetFps,
    this.blur,
    this.vignetteStrength,
    this.colorMatrix,
    this.brightnessFraction,
  });

  /// `left` or `right`.
  final String amblyopicEye;

  /// Fellow-eye contrast as a percentage (converted to a fraction here).
  final double fellowContrastPercent;

  /// Frames in the running mean-luma window.
  final int meanLuminanceWindowFrames;

  /// Current mask texture.
  final int maskTextureId;

  /// Previous mask texture during a cross-fade, or null.
  final int? previousMaskTextureId;

  /// Mask width.
  final int maskWidthPx;

  /// Mask height.
  final int maskHeightPx;

  /// Cross-fade progress 0 to 1.
  final double crossFade;

  /// Encoder.
  final EncoderParams encoder;

  /// 30 or 60.
  final int targetFps;

  /// Optional blur stage.
  final BlurStageParams? blur;

  /// Optional vignette strength (stage enabled when non-null).
  final double? vignetteStrength;

  /// Optional colour matrix (stage enabled when non-null).
  final List<double>? colorMatrix;

  /// Optional brightness fraction the engine applies to the output.
  final double? brightnessFraction;

  /// JSON form matching `engine_params.schema.json`.
  Map<String, Object?> toJson() => <String, Object?>{
        'amblyopicEye': amblyopicEye,
        'fellowContrast': (fellowContrastPercent / 100.0).clamp(0.0, 1.0),
        'meanLuminanceWindowFrames': meanLuminanceWindowFrames,
        'mask': {
          'textureId': maskTextureId,
          'previousTextureId': previousMaskTextureId,
          'widthPx': maskWidthPx,
          'heightPx': maskHeightPx,
          'crossFade': crossFade.clamp(0.0, 1.0),
        },
        'encoder': encoder.toJson(),
        'stages': {
          if (blur != null) 'fixationBlur': blur!.toJson(),
          if (vignetteStrength != null)
            'vignette': {
              'enabled': true,
              'strength': vignetteStrength,
              'budgetMs': 0.5
            },
          if (colorMatrix != null)
            'colorMatrix': {
              'enabled': true,
              'matrix': colorMatrix,
              'budgetMs': 0.5
            },
        },
        'targetFps': targetFps,
        if (brightnessFraction != null)
          'brightnessFraction': brightnessFraction,
      };
}
