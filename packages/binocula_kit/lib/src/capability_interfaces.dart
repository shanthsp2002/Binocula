/// Dart interfaces for the capabilities of KIT-1.0.md section 6.
///
/// The contract table gives each capability's interface in summary; this
/// file is its Dart form. A feature that provides a capability registers an
/// object implementing the matching interface through
/// `FeatureRegistry.provide`; a consumer resolves it from the Kernel and
/// casts to the interface. Interfaces are added here as the features that
/// provide them are built; `calibrationMatrix` arrived with F1,
/// `prescription` and `safetyPauseSource` with F2.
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

/// What features may know about the prescription in force: the dose target
/// and follow-up plan, never the clinical parameters (contrast, masks),
/// which stay in the Core.
final class PrescriptionSummary {
  /// Creates a summary.
  const PrescriptionSummary({
    required this.id,
    required this.childId,
    required this.source,
    required this.validFrom,
    required this.validTo,
    required this.dailyMinutes,
    required this.daysPerWeek,
    required this.courseWeeks,
    required this.followUps,
    required this.followUpGraceDays,
    required this.clinicianLocked,
  });

  /// Parses the JSON form written by [toJson].
  factory PrescriptionSummary.fromJson(Map<String, Object?> j) =>
      PrescriptionSummary(
        id: j['id']! as String,
        childId: j['childId']! as String,
        source: j['source']! as String,
        validFrom: j['validFrom']! as String,
        validTo: j['validTo'] as String?,
        dailyMinutes: j['dailyMinutes']! as int,
        daysPerWeek: j['daysPerWeek']! as int,
        courseWeeks: j['courseWeeks']! as int,
        followUps: (j['followUps']! as List<Object?>).cast<String>(),
        followUpGraceDays: j['followUpGraceDays']! as int,
        clinicianLocked: j['clinicianLocked']! as bool,
      );

  /// Prescription id.
  final String id;

  /// The child.
  final String childId;

  /// `local` or `clinician`.
  final String source;

  /// First day in force (`YYYY-MM-DD`).
  final String validFrom;

  /// Last day in force, or null.
  final String? validTo;

  /// Prescribed minutes per day.
  final int dailyMinutes;

  /// Prescribed days per week.
  final int daysPerWeek;

  /// Course length in weeks.
  final int courseWeeks;

  /// Follow-up visit dates (`YYYY-MM-DD`).
  final List<String> followUps;

  /// Days after a missed follow-up before therapy pauses.
  final int followUpGraceDays;

  /// True if only the clinician may change it.
  final bool clinicianLocked;

  /// Weekly target in minutes.
  int get weeklyMinutes => dailyMinutes * daysPerWeek;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'childId': childId,
        'source': source,
        'validFrom': validFrom,
        'validTo': validTo,
        'dailyMinutes': dailyMinutes,
        'daysPerWeek': daysPerWeek,
        'courseWeeks': courseWeeks,
        'followUps': followUps,
        'followUpGraceDays': followUpGraceDays,
        'clinicianLocked': clinicianLocked,
      };
}

/// The `prescription` capability: the prescription in force and its changes.
abstract interface class PrescriptionProvider {
  /// The current prescription summary, or null when none is set.
  PrescriptionSummary? get current;

  /// Emits after every change of the prescription in force.
  Stream<PrescriptionSummary> get changes;

  /// Records that the parent has seen prescription [id].
  Future<void> acknowledge(String id);
}

/// The `safetyPauseSource` capability: a marker that the providing feature
/// may publish `SafetyPauseRaised` and `SafetyPauseCleared`. The Core keeps
/// the pauses themselves; the feature only names itself.
abstract interface class SafetyPauseSource {
  /// Human-readable name of the source, for the ledger and Parent Settings.
  String get sourceName;
}

/// What the provider of the `prescription` capability must also offer when
/// it is a feature (F5): the full signed prescription documents, so the
/// Core can verify and store them. The Core calls [document] when it sees a
/// `PrescriptionUpdated` from the feature and accepts the prescription only
/// if its Ed25519 signature verifies against [publicKeyFor] the document's
/// `signedBy`; requirement S7, only the clinician changes the dose.
abstract interface class PrescriptionSource {
  /// The full `prescription.schema.json` document with [id], or null.
  Future<Map<String, Object?>?> document(String id);

  /// The 32-byte Ed25519 public key for clinician key [keyId], or null when
  /// the key is not one the parent paired with.
  Future<List<int>?> publicKeyFor(String keyId);
}

/// Outcome of a sync.
final class SyncResult {
  /// Creates a result.
  const SyncResult({
    required this.ok,
    required this.pushedRows,
    required this.receivedItems,
    this.error,
  });

  /// True when the round trip completed.
  final bool ok;

  /// Ledger rows the portal acknowledged.
  final int pushedRows;

  /// Items received from the portal (prescriptions, notes).
  final int receivedItems;

  /// Why it failed, when it did.
  final String? error;
}

/// The `sync` capability.
abstract interface class SyncProvider {
  /// Runs one sync round trip now.
  Future<SyncResult> syncNow();

  /// True when paired and consented, so sync can run.
  bool get canSync;
}

/// One eye's home acuity figure, as other features may see it.
final class EyeAcuity {
  /// Creates a figure.
  const EyeAcuity({required this.logMar, required this.baselineLogMar});

  /// Parses [toJson].
  factory EyeAcuity.fromJson(Map<String, Object?> j) => EyeAcuity(
        logMar: (j['logMar'] as num?)?.toDouble(),
        baselineLogMar: (j['baselineLogMar'] as num?)?.toDouble(),
      );

  /// Measured logMAR (0.0 is 6/6; higher is worse), or null when the child
  /// could not do the test.
  final double? logMar;

  /// The reference value (clinic or first home check), or null.
  final double? baselineLogMar;

  /// Lines (0.1 logMAR) worse than baseline, rounded; negative is better;
  /// null when either value is missing.
  int? get dropLines => logMar == null || baselineLogMar == null
      ? null
      : ((logMar! - baselineLogMar!) / 0.1).round();

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'logMar': logMar,
        'baselineLogMar': baselineLogMar,
      };
}

/// A completed home acuity check, both eyes, monitoring only.
final class AcuitySummary {
  /// Creates a summary.
  const AcuitySummary({
    required this.date,
    required this.left,
    required this.right,
    required this.testDistanceCm,
  });

  /// Parses [toJson].
  factory AcuitySummary.fromJson(Map<String, Object?> j) => AcuitySummary(
        date: j['date']! as String,
        left: EyeAcuity.fromJson((j['left']! as Map).cast<String, Object?>()),
        right: EyeAcuity.fromJson((j['right']! as Map).cast<String, Object?>()),
        testDistanceCm: (j['testDistanceCm']! as num).toDouble(),
      );

  /// `YYYY-MM-DD`.
  final String date;

  /// Left eye.
  final EyeAcuity left;

  /// Right eye.
  final EyeAcuity right;

  /// Distance the check was run at.
  final double testDistanceCm;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'date': date,
        'left': left.toJson(),
        'right': right.toJson(),
        'testDistanceCm': testDistanceCm,
      };
}

/// The `acuityCheck` capability (F6): the latest home check and a stream
/// of new ones. Running a check is the providing feature's own UI flow.
abstract interface class AcuityCheckProvider {
  /// The most recent completed check, or null.
  AcuitySummary? get latest;

  /// Each completed check as it finishes.
  Stream<AcuitySummary> get results;
}
