/// The daily fellow-eye contrast decision (`Specs/contrast/RAMP.md`).
///
/// [nextContrast] is a pure function evaluated once per calendar day at the
/// first session start. The ten rules are applied in the order RAMP.md
/// numbers them; the test replays every vector in `vectors.json` and the
/// 30-day scenario.
library;

import 'prescription.dart';

/// Why the contrast is what it is today
/// (`contrast_state.schema.json#/properties/reason`).
enum ContrastReason {
  /// First evaluation.
  initial,

  /// Fixed policy.
  fixed,

  /// Previous day below the qualifying dose.
  noChangeNotQualified,

  /// Already at the ceiling.
  noChangeAtMax,

  /// Difficulty reported but already at the floor.
  noChangeAtMin,

  /// No sessions the previous calendar day.
  noChangeNoPriorDay,

  /// Stepped up after a qualifying day.
  stepUpQualified,

  /// Stepped down after a difficulty report.
  stepDownDifficulty,

  /// Clinician set today's value.
  clinicianOverride,

  /// The policy changed; held at the current value.
  policyChanged,
}

/// Today's contrast decision (`contrast_state.schema.json` without
/// `childId` and `evaluatedAt`, which the caller adds).
final class ContrastState {
  /// Creates a state.
  const ContrastState({
    required this.date,
    required this.fellowContrastPercent,
    required this.previousPercent,
    required this.policyType,
    required this.reason,
    required this.qualifyingMinutesObserved,
  });

  /// Parses the JSON form (as in `vectors.json` and the database).
  factory ContrastState.fromJson(Map<String, Object?> j) => ContrastState(
        date: j['date']! as String,
        fellowContrastPercent: (j['fellowContrastPercent']! as num).toDouble(),
        previousPercent: (j['previousPercent'] as num?)?.toDouble(),
        policyType: j['policyType']! as String,
        reason: ContrastReason.values.byName(j['reason']! as String),
        qualifyingMinutesObserved:
            (j['qualifyingMinutesObserved'] as num?)?.toDouble(),
      );

  /// `YYYY-MM-DD`.
  final String date;

  /// Contrast in force.
  final double fellowContrastPercent;

  /// Contrast before this decision, or null on the first day.
  final double? previousPercent;

  /// `ramp` or `fixed`.
  final String policyType;

  /// Why.
  final ContrastReason reason;

  /// Attentive minutes observed the previous day, or null.
  final double? qualifyingMinutesObserved;

  /// JSON form. Nulls are kept so vectors compare exactly; the database
  /// writer strips them to satisfy the schema.
  Map<String, Object?> toJson() => <String, Object?>{
        'date': date,
        'fellowContrastPercent': fellowContrastPercent,
        'previousPercent': previousPercent,
        'policyType': policyType,
        'reason': reason.name,
        'qualifyingMinutesObserved': qualifyingMinutesObserved,
      };

  /// JSON form for storage, with `childId` and `evaluatedAt` added and
  /// nulls removed (the schema has no nullable fields).
  Map<String, Object?> toStoredJson(
          {required String childId, required String evaluatedAt}) =>
      <String, Object?>{
        'childId': childId,
        ...toJson()..removeWhere((_, v) => v == null),
        'evaluatedAt': evaluatedAt,
      };
}

double _clamp(double x, double lo, double hi) =>
    x < lo ? lo : (x > hi ? hi : x);

/// Decides today's fellow-eye contrast. Arguments mirror the inputs table in
/// RAMP.md: [previousDayAttentiveSeconds] is null when the child had no
/// session the previous calendar day.
ContrastState nextContrast({
  required ContrastPolicy policy,
  required String today,
  required ContrastState? state,
  required int? previousDayAttentiveSeconds,
  required bool difficultyReported,
  required double? clinicianOverridePercent,
  required bool policyChanged,
}) {
  final previous = state?.fellowContrastPercent;
  final observed = previousDayAttentiveSeconds == null
      ? null
      : previousDayAttentiveSeconds / 60.0;
  ContrastState result(double percent, ContrastReason reason) => ContrastState(
        date: today,
        fellowContrastPercent: percent,
        previousPercent: previous,
        policyType: policy.type,
        reason: reason,
        qualifyingMinutesObserved: observed,
      );

  // Rule 1: idempotent within a day.
  if (state != null && state.date == today) {
    return state;
  }
  // Rule 2: fixed policy.
  if (policy is FixedPolicy) {
    return result(policy.percent, ContrastReason.fixed);
  }
  final ramp = policy as RampPolicy;
  final lo = ramp.minPercent, hi = ramp.maxPercent;
  // Rule 3: clinician override.
  if (clinicianOverridePercent != null) {
    return result(_clamp(clinicianOverridePercent, lo, hi),
        ContrastReason.clinicianOverride);
  }
  // Rule 4: first evaluation.
  if (state == null) {
    return result(_clamp(ramp.startPercent, lo, hi), ContrastReason.initial);
  }
  final current = state.fellowContrastPercent;
  // Rule 5: policy changed.
  if (policyChanged) {
    return result(_clamp(current, lo, hi), ContrastReason.policyChanged);
  }
  // Rule 6: difficulty.
  if (difficultyReported) {
    if (current <= lo) {
      return result(lo, ContrastReason.noChangeAtMin);
    }
    return result(_clamp(current - ramp.stepDownPercent, lo, hi),
        ContrastReason.stepDownDifficulty);
  }
  // Rule 7: no previous day.
  if (previousDayAttentiveSeconds == null) {
    return result(current, ContrastReason.noChangeNoPriorDay);
  }
  // Rule 8: not qualified.
  if (previousDayAttentiveSeconds < ramp.qualifyingMinutes * 60) {
    return result(current, ContrastReason.noChangeNotQualified);
  }
  // Rule 9: at maximum.
  if (current >= hi) {
    return result(hi, ContrastReason.noChangeAtMax);
  }
  // Rule 10: step up.
  return result(_clamp(current + ramp.stepUpPercent, lo, hi),
      ContrastReason.stepUpQualified);
}
