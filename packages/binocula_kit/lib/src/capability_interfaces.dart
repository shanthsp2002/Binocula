/// Dart interfaces for the capabilities of KIT-1.0.md section 6.
///
/// The contract table gives each capability's interface in summary; this
/// file is its Dart form. A feature that provides a capability registers an
/// object implementing the matching interface through
/// `FeatureRegistry.provide`; a consumer resolves it from the Kernel and
/// casts to the interface. Interfaces are added here as the features that
/// provide them are built; `calibrationMatrix` arrived with F1.
library;

/// A row-major 3x3 matrix as nine numbers (`common.schema.json#/$defs/matrix3`).
typedef Matrix3 = List<double>;

/// The identity matrix: the Core default for `calibrationMatrix`.
const Matrix3 identityMatrix3 = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];

/// Which colour filter sits over an eye of the anaglyph glasses.
enum FilterColor {
  /// Red filter; passes the red channel.
  red,

  /// Cyan filter; passes green and blue.
  cyan,

  /// Blue filter; passes blue and some green. Treated as cyan by the
  /// encoder, which drives both green and blue for the fellow image.
  blue,
}

/// Everything F1 measured about this device with one pair of glasses.
///
/// The Core consumes it as: `crosstalkMatrix` into the encoder's
/// calibration matrix, `brightnessFraction` into the engine parameters,
/// `leftFilter`/`rightFilter` to choose the amblyopic channel, and
/// `measuredPxPerCm` (when present) to correct the device geometry.
final class DisplayCalibration {
  /// Creates a calibration record.
  const DisplayCalibration({
    required this.deviceId,
    required this.glassesModel,
    required this.leftFilter,
    required this.rightFilter,
    required this.crosstalkMatrix,
    required this.measuredCrosstalk,
    required this.brightnessFraction,
    required this.screenSizeConfirmed,
    required this.measuredPxPerCm,
    required this.calibratedAt,
  });

  /// Parses the JSON form written by [toJson].
  factory DisplayCalibration.fromJson(Map<String, Object?> j) =>
      DisplayCalibration(
        deviceId: j['deviceId']! as String,
        glassesModel: j['glassesModel']! as String,
        leftFilter: FilterColor.values.byName(j['leftFilter']! as String),
        rightFilter: FilterColor.values.byName(j['rightFilter']! as String),
        crosstalkMatrix: (j['crosstalkMatrix']! as List<Object?>)
            .map((e) => (e! as num).toDouble())
            .toList(growable: false),
        measuredCrosstalk: (j['measuredCrosstalk']! as num).toDouble(),
        brightnessFraction: (j['brightnessFraction'] as num?)?.toDouble(),
        screenSizeConfirmed: j['screenSizeConfirmed']! as bool,
        measuredPxPerCm: (j['measuredPxPerCm'] as num?)?.toDouble(),
        calibratedAt: j['calibratedAt']! as String,
      );

  /// The Core default: identity matrix, red-left/cyan-right glasses, nothing
  /// measured.
  factory DisplayCalibration.defaults(String deviceId) => DisplayCalibration(
        deviceId: deviceId,
        glassesModel: 'default',
        leftFilter: FilterColor.red,
        rightFilter: FilterColor.cyan,
        crosstalkMatrix: identityMatrix3,
        measuredCrosstalk: 0,
        brightnessFraction: null,
        screenSizeConfirmed: false,
        measuredPxPerCm: null,
        calibratedAt: '',
      );

  /// Opaque device identifier the calibration belongs to.
  final String deviceId;

  /// Glasses model identifier from F1's catalogue.
  final String glassesModel;

  /// Filter over the left eye.
  final FilterColor leftFilter;

  /// Filter over the right eye.
  final FilterColor rightFilter;

  /// Row-major 3x3 compensation matrix for the encoder.
  final Matrix3 crosstalkMatrix;

  /// Largest leak fraction measured in the last pass (0 to 1).
  final double measuredCrosstalk;

  /// Brightness the parent chose, as a fraction of maximum, or null to keep
  /// the Core's target.
  final double? brightnessFraction;

  /// True once the parent completed the physical screen-size check.
  final bool screenSizeConfirmed;

  /// Pixels per centimetre measured in the screen-size check, or null when
  /// the platform value was confirmed within tolerance.
  final double? measuredPxPerCm;

  /// ISO timestamp of the calibration, empty for defaults.
  final String calibratedAt;

  /// True if this is a stored measurement rather than [defaults].
  bool get isMeasured => calibratedAt.isNotEmpty;

  /// JSON form; round-trips through [DisplayCalibration.fromJson].
  Map<String, Object?> toJson() => <String, Object?>{
        'deviceId': deviceId,
        'glassesModel': glassesModel,
        'leftFilter': leftFilter.name,
        'rightFilter': rightFilter.name,
        'crosstalkMatrix': crosstalkMatrix,
        'measuredCrosstalk': measuredCrosstalk,
        'brightnessFraction': brightnessFraction,
        'screenSizeConfirmed': screenSizeConfirmed,
        'measuredPxPerCm': measuredPxPerCm,
        'calibratedAt': calibratedAt,
      };
}

/// The `calibrationMatrix` capability: the matrix in force, a stream of
/// changes, and the full record the matrix came from.
abstract interface class CalibrationMatrixProvider {
  /// The compensation matrix in force (identity by default).
  Matrix3 get current;

  /// Emits the new matrix after every calibration.
  Stream<Matrix3> get changes;

  /// The full record behind [current].
  DisplayCalibration get calibration;
}
