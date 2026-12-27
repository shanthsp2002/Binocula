/// The prescription (`prescription.schema.json`, design section 5.2).
///
/// A prescription comes either from the clinician (feature F5, signed) or is
/// entered locally behind the parent gate. The Core treats both the same way
/// except that a `clinicianLocked` prescription cannot be edited locally.
library;

/// How the fellow-eye contrast is chosen each day. Mirrors
/// `prescription.schema.json#/properties/contrastPolicy`.
sealed class ContrastPolicy {
  const ContrastPolicy();

  /// Parses the JSON form.
  factory ContrastPolicy.fromJson(Map<String, Object?> j) =>
      switch (j['type']) {
        'ramp' => RampPolicy(
            startPercent: (j['startPercent']! as num).toDouble(),
            stepUpPercent: (j['stepUpPercent']! as num).toDouble(),
            stepDownPercent: (j['stepDownPercent']! as num).toDouble(),
            qualifyingMinutes: j['qualifyingMinutes']! as int,
            minPercent: (j['minPercent']! as num).toDouble(),
            maxPercent: (j['maxPercent']! as num).toDouble(),
          ),
        'fixed' => FixedPolicy((j['percent']! as num).toDouble()),
        _ => throw FormatException('unknown contrastPolicy type', j),
      };

  /// `ramp` or `fixed`.
  String get type;

  /// JSON form.
  Map<String, Object?> toJson();

  /// A string that changes whenever any parameter changes; the ramp uses it
  /// to detect `policyChanged` (RAMP.md rule 5).
  String get fingerprint =>
      toJson().entries.map((e) => '${e.key}=${e.value}').join(';');
}

/// Daily ramp policy (PEDIG-style).
final class RampPolicy extends ContrastPolicy {
  /// Creates a ramp policy.
  const RampPolicy({
    required this.startPercent,
    required this.stepUpPercent,
    required this.stepDownPercent,
    required this.qualifyingMinutes,
    required this.minPercent,
    required this.maxPercent,
  });

  /// Contrast on the first day.
  final double startPercent;

  /// Increase after a qualifying day.
  final double stepUpPercent;

  /// Decrease after a reported difficulty.
  final double stepDownPercent;

  /// Attentive minutes the previous day must reach to step up.
  final int qualifyingMinutes;

  /// Floor.
  final double minPercent;

  /// Ceiling.
  final double maxPercent;

  @override
  String get type => 'ramp';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'ramp',
        'startPercent': startPercent,
        'stepUpPercent': stepUpPercent,
        'stepDownPercent': stepDownPercent,
        'qualifyingMinutes': qualifyingMinutes,
        'minPercent': minPercent,
        'maxPercent': maxPercent,
      };
}

/// Constant contrast policy.
final class FixedPolicy extends ContrastPolicy {
  /// Creates a fixed policy at [percent].
  const FixedPolicy(this.percent);

  /// The constant fellow-eye contrast.
  final double percent;

  @override
  String get type => 'fixed';

  @override
  Map<String, Object?> toJson() =>
      <String, Object?>{'type': 'fixed', 'percent': percent};
}

/// Mask policy (`prescription.schema.json#/properties/maskPolicy`).
final class MaskPolicy {
  /// Creates a mask policy.
  const MaskPolicy({
    required this.coverageFraction,
    required this.featureSizeDeg,
    required this.softEdgeDeg,
    required this.rotationSeconds,
    required this.crossFadeSeconds,
    required this.styles,
  });

  /// Parses the JSON form.
  factory MaskPolicy.fromJson(Map<String, Object?> j) => MaskPolicy(
        coverageFraction: (j['coverageFraction']! as num).toDouble(),
        featureSizeDeg: (j['featureSizeDeg']! as num).toDouble(),
        softEdgeDeg: (j['softEdgeDeg']! as num).toDouble(),
        rotationSeconds: (j['rotationSeconds']! as num).toDouble(),
        crossFadeSeconds: (j['crossFadeSeconds']! as num).toDouble(),
        styles: (j['styles']! as List<Object?>).cast<String>(),
      );

  /// Target coverage of each eye-only region.
  final double coverageFraction;

  /// Feature size in degrees.
  final double featureSizeDeg;

  /// Soft edge in degrees.
  final double softEdgeDeg;

  /// Seconds between rotations.
  final double rotationSeconds;

  /// Seconds of cross-fade.
  final double crossFadeSeconds;

  /// Allowed styles, in the order the rotation picks from.
  final List<String> styles;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'coverageFraction': coverageFraction,
        'featureSizeDeg': featureSizeDeg,
        'softEdgeDeg': softEdgeDeg,
        'rotationSeconds': rotationSeconds,
        'crossFadeSeconds': crossFadeSeconds,
        'styles': styles,
      };
}

/// Optional fixation blur settings (only used when feature F4 is present).
final class FixationBlurPolicy {
  /// Creates blur settings.
  const FixationBlurPolicy(
      {required this.radiusDeg,
      required this.sigmaDeg,
      required this.edgeFeatherDeg});

  /// Parses the JSON form.
  factory FixationBlurPolicy.fromJson(Map<String, Object?> j) =>
      FixationBlurPolicy(
        radiusDeg: (j['radiusDeg']! as num).toDouble(),
        sigmaDeg: (j['sigmaDeg']! as num).toDouble(),
        edgeFeatherDeg: (j['edgeFeatherDeg']! as num).toDouble(),
      );

  /// Disc radius.
  final double radiusDeg;

  /// Gaussian sigma.
  final double sigmaDeg;

  /// Feather width.
  final double edgeFeatherDeg;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'radiusDeg': radiusDeg,
        'sigmaDeg': sigmaDeg,
        'edgeFeatherDeg': edgeFeatherDeg
      };
}

/// A prescription. Immutable; a change is a new prescription with a new id.
final class Prescription {
  /// Creates a prescription. Prefer [Prescription.fromJson].
  const Prescription({
    required this.id,
    required this.childId,
    required this.source,
    required this.validFrom,
    required this.validTo,
    required this.dailyMinutes,
    required this.daysPerWeek,
    required this.courseWeeks,
    required this.minBlockMinutes,
    required this.maxBlockMinutes,
    required this.contrastPolicy,
    required this.maskPolicy,
    required this.fixationBlur,
    required this.clinicianLocked,
    required this.followUps,
    required this.followUpGraceDays,
    required this.signedBy,
    required this.signature,
    required this.notes,
  });

  /// Parses the JSON form. Throws [FormatException] on a missing field; the
  /// schema is enforced separately in tests and at the F5 boundary.
  factory Prescription.fromJson(Map<String, Object?> j) => Prescription(
        id: j['id']! as String,
        childId: j['childId']! as String,
        source: j['source']! as String,
        validFrom: j['validFrom']! as String,
        validTo: j['validTo'] as String?,
        dailyMinutes: j['dailyMinutes']! as int,
        daysPerWeek: j['daysPerWeek']! as int,
        courseWeeks: j['courseWeeks']! as int,
        minBlockMinutes: j['minBlockMinutes']! as int,
        maxBlockMinutes: j['maxBlockMinutes']! as int,
        contrastPolicy: ContrastPolicy.fromJson(
            j['contrastPolicy']! as Map<String, Object?>),
        maskPolicy:
            MaskPolicy.fromJson(j['maskPolicy']! as Map<String, Object?>),
        fixationBlur: j['fixationBlur'] == null
            ? null
            : FixationBlurPolicy.fromJson(
                j['fixationBlur']! as Map<String, Object?>),
        clinicianLocked: j['clinicianLocked']! as bool,
        followUps: (j['followUps']! as List<Object?>).cast<String>(),
        followUpGraceDays: (j['followUpGraceDays'] as int?) ?? 14,
        signedBy: j['signedBy'] as String?,
        signature: j['signature'] as String?,
        notes: j['notes'] as String?,
      );

  /// UUID.
  final String id;

  /// The child.
  final String childId;

  /// `local` or `clinician`.
  final String source;

  /// First day in force (`YYYY-MM-DD`).
  final String validFrom;

  /// Last day in force, if any.
  final String? validTo;

  /// Prescribed minutes per day.
  final int dailyMinutes;

  /// Prescribed days per week.
  final int daysPerWeek;

  /// Course length.
  final int courseWeeks;

  /// Shortest block the parent is offered.
  final int minBlockMinutes;

  /// Longest block.
  final int maxBlockMinutes;

  /// Contrast policy.
  final ContrastPolicy contrastPolicy;

  /// Mask policy.
  final MaskPolicy maskPolicy;

  /// Blur settings, if the clinician set them.
  final FixationBlurPolicy? fixationBlur;

  /// True if only the clinician may change it.
  final bool clinicianLocked;

  /// Follow-up visit dates.
  final List<String> followUps;

  /// Days after a missed follow-up before therapy pauses.
  final int followUpGraceDays;

  /// Clinician key id, for clinician prescriptions.
  final String? signedBy;

  /// Signature over the content, for clinician prescriptions.
  final String? signature;

  /// Free text from the clinician.
  final String? notes;

  /// Prescribed seconds per day.
  int get prescribedSecondsPerDay => dailyMinutes * 60;

  /// True if a follow-up date plus the grace period lies before [today]
  /// (`YYYY-MM-DD`): therapy must pause until the clinician records the
  /// visit (requirement C6, risk R3).
  bool isFollowUpOverdue(String today) {
    final t = DateTime.parse(today);
    for (final f in followUps) {
      final deadline = DateTime.parse(f).add(Duration(days: followUpGraceDays));
      if (t.isAfter(deadline)) return true;
    }
    return false;
  }

  /// True if [today] lies within `[validFrom, validTo]`.
  bool isValidOn(String today) {
    final t = DateTime.parse(today);
    if (t.isBefore(DateTime.parse(validFrom))) return false;
    final to = validTo;
    return to == null || !t.isAfter(DateTime.parse(to));
  }

  /// JSON form (schema-shaped; optional fields omitted when null).
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'childId': childId,
        'source': source,
        if (signedBy != null) 'signedBy': signedBy,
        if (signature != null) 'signature': signature,
        'validFrom': validFrom,
        if (validTo != null) 'validTo': validTo,
        'dailyMinutes': dailyMinutes,
        'daysPerWeek': daysPerWeek,
        'courseWeeks': courseWeeks,
        'minBlockMinutes': minBlockMinutes,
        'maxBlockMinutes': maxBlockMinutes,
        'contrastPolicy': contrastPolicy.toJson(),
        'maskPolicy': maskPolicy.toJson(),
        if (fixationBlur != null) 'fixationBlur': fixationBlur!.toJson(),
        'clinicianLocked': clinicianLocked,
        'followUps': followUps,
        'followUpGraceDays': followUpGraceDays,
        if (notes != null) 'notes': notes,
      };
}
