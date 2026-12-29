/// The parent's local prescription form (plan, workstream D: "the local
/// prescription entry behind the gate"), as a validated draft that becomes
/// a Core [Prescription].
///
/// A local prescription carries what a parent can sensibly set, dose and
/// block bounds and the starting contrast, and takes everything else (mask
/// and blur geometry, ramp steps) from `therapy_geometry.json` and the
/// ramp defaults, so that home use stays inside the reviewed envelope. A
/// clinician's prescription (F5) replaces it and locks these fields.
library;

import 'package:binocula_core/binocula_core.dart';

/// Lowest daily dose the form allows, minutes.
const int minDailyMinutes = 20;

/// Highest daily dose the form allows, minutes.
const int maxDailyMinutes = 120;

/// Shortest block, minutes.
const int minBlockMinutesAllowed = 10;

/// Longest block, minutes (design 8: up to 30 for older children; 45 is
/// the hard cap a clinician may ask for).
const int maxBlockMinutesAllowed = 45;

/// Lowest starting contrast, percent.
const double minStartPercent = 10;

/// Highest starting contrast, percent.
const double maxStartPercent = 100;

/// Ramp defaults for a local prescription (mirrors the valid example
/// `local_ramp.json` and `Specs/contrast`).
const double defaultStepUpPercent = 5;

/// Ramp step down on a reported difficulty, percent.
const double defaultStepDownPercent = 5;

/// Attentive minutes that qualify a day for a step up.
const int defaultQualifyingMinutes = 15;

/// Floor of the ramp, percent.
const double defaultMinPercent = 10;

/// Days after a missed follow-up before therapy pauses.
const int defaultFollowUpGraceDays = 14;

/// What is wrong with a draft.
enum PrescriptionDraftError {
  /// Daily minutes outside the allowed range.
  dailyMinutesOutOfRange,

  /// Days per week outside 1 to 7.
  daysPerWeekOutOfRange,

  /// Course length outside 1 to 52 weeks.
  courseWeeksOutOfRange,

  /// Block bounds outside the allowed range or min above max.
  blockBoundsInvalid,

  /// Blocks could never add up to the day (min block above daily minutes).
  blocksExceedDay,

  /// Starting contrast outside the allowed range.
  startPercentOutOfRange,
}

/// The form's state.
final class LocalPrescriptionDraft {
  /// Creates a draft with the design's defaults for a school-age child.
  const LocalPrescriptionDraft(
      {this.dailyMinutes = 60,
      this.daysPerWeek = 6,
      this.courseWeeks = 12,
      this.minBlockMinutes = 15,
      this.maxBlockMinutes = 30,
      this.startPercent = 20,
      this.fixationBlur = true});

  /// Defaults by age (design A3: 15 to 25 minute blocks for ages 4 to 6).
  factory LocalPrescriptionDraft.forAge(int ageYears) => ageYears <= 6
      ? const LocalPrescriptionDraft(
          dailyMinutes: 45, minBlockMinutes: 15, maxBlockMinutes: 25)
      : const LocalPrescriptionDraft();

  /// Prescribed attentive minutes per day.
  final int dailyMinutes;

  /// Therapy days per week.
  final int daysPerWeek;

  /// Course length in weeks.
  final int courseWeeks;

  /// Shortest block proposed.
  final int minBlockMinutes;

  /// Longest block proposed.
  final int maxBlockMinutes;

  /// Fellow-eye contrast on day one, percent.
  final double startPercent;

  /// Whether the fixation blur stage is prescribed (used only when F4 runs).
  final bool fixationBlur;

  /// A copy with the given fields replaced.
  LocalPrescriptionDraft copyWith(
          {int? dailyMinutes,
          int? daysPerWeek,
          int? courseWeeks,
          int? minBlockMinutes,
          int? maxBlockMinutes,
          double? startPercent,
          bool? fixationBlur}) =>
      LocalPrescriptionDraft(
          dailyMinutes: dailyMinutes ?? this.dailyMinutes,
          daysPerWeek: daysPerWeek ?? this.daysPerWeek,
          courseWeeks: courseWeeks ?? this.courseWeeks,
          minBlockMinutes: minBlockMinutes ?? this.minBlockMinutes,
          maxBlockMinutes: maxBlockMinutes ?? this.maxBlockMinutes,
          startPercent: startPercent ?? this.startPercent,
          fixationBlur: fixationBlur ?? this.fixationBlur);

  /// Every problem with the draft.
  List<PrescriptionDraftError> validate() {
    final e = <PrescriptionDraftError>[];
    if (dailyMinutes < minDailyMinutes || dailyMinutes > maxDailyMinutes) {
      e.add(PrescriptionDraftError.dailyMinutesOutOfRange);
    }
    if (daysPerWeek < 1 || daysPerWeek > 7) {
      e.add(PrescriptionDraftError.daysPerWeekOutOfRange);
    }
    if (courseWeeks < 1 || courseWeeks > 52) {
      e.add(PrescriptionDraftError.courseWeeksOutOfRange);
    }
    if (minBlockMinutes < minBlockMinutesAllowed ||
        maxBlockMinutes > maxBlockMinutesAllowed ||
        minBlockMinutes > maxBlockMinutes) {
      e.add(PrescriptionDraftError.blockBoundsInvalid);
    } else if (minBlockMinutes > dailyMinutes) {
      e.add(PrescriptionDraftError.blocksExceedDay);
    }
    if (startPercent < minStartPercent || startPercent > maxStartPercent) {
      e.add(PrescriptionDraftError.startPercentOutOfRange);
    }
    return e;
  }

  /// Whether [toPrescription] will succeed.
  bool get isValid => validate().isEmpty;

  /// Builds the prescription for [childId] starting on [validFrom]
  /// (`YYYY-MM-DD`), with mask and blur geometry from [geometry]. Throws
  /// [StateError] unless [isValid].
  Prescription toPrescription(
      {required String id,
      required String childId,
      required String validFrom,
      required TherapyGeometry geometry}) {
    if (!isValid) throw StateError('draft is not valid: ${validate()}');
    final mask = geometry.mask;
    final blur = geometry.blur;
    return Prescription(
        id: id,
        childId: childId,
        source: 'local',
        validFrom: validFrom,
        validTo: null,
        dailyMinutes: dailyMinutes,
        daysPerWeek: daysPerWeek,
        courseWeeks: courseWeeks,
        minBlockMinutes: minBlockMinutes,
        maxBlockMinutes: maxBlockMinutes,
        contrastPolicy: RampPolicy(
            startPercent: startPercent,
            stepUpPercent: defaultStepUpPercent,
            stepDownPercent: defaultStepDownPercent,
            qualifyingMinutes: defaultQualifyingMinutes,
            minPercent: defaultMinPercent,
            maxPercent: maxStartPercent),
        maskPolicy: MaskPolicy(
            coverageFraction: mask.coverageFraction,
            featureSizeDeg: mask.featureSizeDeg,
            softEdgeDeg: mask.softEdgeDeg,
            rotationSeconds: mask.rotationSeconds,
            crossFadeSeconds: mask.crossFadeSeconds,
            styles: List<String>.of(mask.styles)),
        fixationBlur: fixationBlur
            ? FixationBlurPolicy(
                radiusDeg: blur.radiusDeg,
                sigmaDeg: blur.sigmaDeg,
                edgeFeatherDeg: blur.edgeFeatherDeg)
            : null,
        clinicianLocked: false,
        followUps: const <String>[],
        followUpGraceDays: defaultFollowUpGraceDays,
        signedBy: null,
        signature: null,
        notes: null);
  }
}
