/// The therapy constants in degrees, centimetres and nits
/// (`Specs/devices/therapy_geometry.json`), parsed into a typed object.
///
/// The app bundles that file as an asset; nothing in the Core hard-codes a
/// therapy number. Changing a constant is a data change reviewed by a
/// clinician, not a code change (ADR 0003).
library;

/// Mask constants (`mask` section).
final class MaskGeometry {
  /// Creates mask constants.
  const MaskGeometry({
    required this.coverageFraction,
    required this.featureSizeDeg,
    required this.softEdgeDeg,
    required this.rotationSeconds,
    required this.crossFadeSeconds,
    required this.minFeaturePx,
    required this.maxFeaturePx,
    required this.styles,
  });

  /// Target fraction of the viewport covered by each eye-only region.
  final double coverageFraction;

  /// Blob diameter, bar width or patch side in degrees.
  final double featureSizeDeg;

  /// Soft edge width in degrees.
  final double softEdgeDeg;

  /// Seconds between mask rotations.
  final double rotationSeconds;

  /// Seconds of cross-fade at a rotation.
  final double crossFadeSeconds;

  /// Smallest acceptable feature size in pixels (sets the closest distance).
  final double minFeaturePx;

  /// Largest acceptable feature size in pixels (sets the farthest distance).
  final double maxFeaturePx;

  /// Allowed mask styles.
  final List<String> styles;
}

/// Fixation blur constants (`fixationBlur` section).
final class BlurGeometry {
  /// Creates blur constants.
  const BlurGeometry({
    required this.radiusDeg,
    required this.sigmaDeg,
    required this.edgeFeatherDeg,
    required this.minRadiusPx,
  });

  /// Blur disc radius in degrees.
  final double radiusDeg;

  /// Gaussian sigma in degrees.
  final double sigmaDeg;

  /// Feather width in degrees.
  final double edgeFeatherDeg;

  /// Smallest acceptable radius in pixels.
  final double minRadiusPx;
}

/// All therapy constants.
final class TherapyGeometry {
  /// Creates the constants. Prefer [TherapyGeometry.fromJson].
  const TherapyGeometry({
    required this.version,
    required this.defaultDistanceCm,
    required this.toleranceFraction,
    required this.minDiagonalInches,
    required this.minHorizontalFieldDeg,
    required this.maxHorizontalFieldDeg,
    required this.mask,
    required this.blur,
    required this.targetNits,
    required this.minNits,
    required this.maxNits,
    required this.tier1TargetFps,
    required this.tier2LockedFps,
  });

  /// Parses `therapy_geometry.json`.
  factory TherapyGeometry.fromJson(Map<String, Object?> json) {
    final dist = json['viewingDistanceCm']! as Map<String, Object?>;
    final req = json['screenRequirements']! as Map<String, Object?>;
    final mask = json['mask']! as Map<String, Object?>;
    final blur = json['fixationBlur']! as Map<String, Object?>;
    final lum = json['luminance']! as Map<String, Object?>;
    final fps = json['frameRate']! as Map<String, Object?>;
    return TherapyGeometry(
      version: json['version']! as String,
      defaultDistanceCm: <String, double>{
        'phone': (dist['phone']! as num).toDouble(),
        'smallTablet': (dist['smallTablet']! as num).toDouble(),
        'tablet': (dist['tablet']! as num).toDouble(),
      },
      toleranceFraction: (dist['toleranceFraction']! as num).toDouble(),
      minDiagonalInches: (req['minDiagonalInches']! as num).toDouble(),
      minHorizontalFieldDeg: (req['minHorizontalFieldDeg']! as num).toDouble(),
      maxHorizontalFieldDeg: (req['maxHorizontalFieldDeg']! as num).toDouble(),
      mask: MaskGeometry(
        coverageFraction: (mask['coverageFraction']! as num).toDouble(),
        featureSizeDeg: (mask['featureSizeDeg']! as num).toDouble(),
        softEdgeDeg: (mask['softEdgeDeg']! as num).toDouble(),
        rotationSeconds: (mask['rotationSeconds']! as num).toDouble(),
        crossFadeSeconds: (mask['crossFadeSeconds']! as num).toDouble(),
        minFeaturePx: (mask['minFeaturePx']! as num).toDouble(),
        maxFeaturePx: (mask['maxFeaturePx']! as num).toDouble(),
        styles: (mask['styles']! as List<Object?>).cast<String>(),
      ),
      blur: BlurGeometry(
        radiusDeg: (blur['radiusDeg']! as num).toDouble(),
        sigmaDeg: (blur['sigmaDeg']! as num).toDouble(),
        edgeFeatherDeg: (blur['edgeFeatherDeg']! as num).toDouble(),
        minRadiusPx: (blur['minRadiusPx']! as num).toDouble(),
      ),
      targetNits: (lum['targetNits']! as num).toDouble(),
      minNits: (lum['minNits']! as num).toDouble(),
      maxNits: (lum['maxNits']! as num).toDouble(),
      tier1TargetFps: fps['tier1TargetFps']! as int,
      tier2LockedFps: fps['tier2LockedFps']! as int,
    );
  }

  /// Semantic version of the constants file.
  final String version;

  /// Default viewing distance per form factor (`phone`, `smallTablet`, `tablet`).
  final Map<String, double> defaultDistanceCm;

  /// Tolerance band around the default distance as a fraction.
  final double toleranceFraction;

  /// Screens below this diagonal refuse therapy.
  final double minDiagonalInches;

  /// Horizontal field floor (sets the farthest distance).
  final double minHorizontalFieldDeg;

  /// Horizontal field ceiling (sets the closest distance).
  final double maxHorizontalFieldDeg;

  /// Mask constants.
  final MaskGeometry mask;

  /// Blur constants.
  final BlurGeometry blur;

  /// Target white luminance.
  final double targetNits;

  /// Lower bound of the luminance band.
  final double minNits;

  /// Upper bound of the luminance band.
  final double maxNits;

  /// Frame-rate target on tier-1 devices.
  final int tier1TargetFps;

  /// Locked frame rate on tier-2 devices.
  final int tier2LockedFps;
}
