/// What the child's start screen shows, derived from a [DayPlan] (design
/// 5.10 "Start": Play, avatar, today's ring).
///
/// The screen draws a ring and either a Play button or a calm "ask a grown
/// up" state; this model decides which, and tells the parent screen why in
/// one word per cause.
library;

import 'package:binocula_core/binocula_core.dart';

import '../day_planner.dart';

/// Why Play is not available.
enum StartBlocker {
  /// No prescription exists yet; the parent enters one or pairs a clinic.
  noPrescription,

  /// Today lies outside the prescription's dates.
  prescriptionNotValidToday,

  /// A follow-up visit is overdue past the grace period.
  followUpOverdue,

  /// A safety pause is open.
  safetyPauseOpen,

  /// This device may not run therapy (screen too small or no valid distance).
  deviceNotAllowed,

  /// Today's dose is complete.
  doneForToday,
}

/// The start screen's state.
final class StartState {
  /// Creates a state.
  const StartState(
      {required this.ringFraction,
      required this.minutesDone,
      required this.minutesPrescribed,
      required this.blockMinutes,
      required this.blockers});

  /// Derives the state from [plan].
  factory StartState.fromPlan(DayPlan plan) {
    final blockers = <StartBlocker>[
      for (final b in plan.gate.blocks)
        switch (b) {
          TherapyBlock.noPrescription => StartBlocker.noPrescription,
          TherapyBlock.prescriptionNotValidToday =>
            StartBlocker.prescriptionNotValidToday,
          TherapyBlock.followUpOverdue => StartBlocker.followUpOverdue,
          TherapyBlock.safetyPauseOpen => StartBlocker.safetyPauseOpen,
          TherapyBlock.deviceNotAllowed => StartBlocker.deviceNotAllowed,
        },
    ];
    final rx = plan.prescription;
    final summary = plan.summary;
    final done = summary?.attentiveSeconds ?? 0;
    final prescribed = rx == null ? 0 : rx.dailyMinutes * 60;
    if (blockers.isEmpty && plan.nextBlockMinutes == null && rx != null) {
      blockers.add(StartBlocker.doneForToday);
    }
    return StartState(
        ringFraction: prescribed == 0 ? 0 : (done / prescribed).clamp(0.0, 1.0),
        minutesDone: done ~/ 60,
        minutesPrescribed: prescribed ~/ 60,
        blockMinutes: plan.canStart ? plan.nextBlockMinutes : null,
        blockers: List<StartBlocker>.unmodifiable(blockers));
  }

  /// Today's attentive share of the prescribed dose, 0 to 1.
  final double ringFraction;

  /// Attentive minutes logged today.
  final int minutesDone;

  /// Prescribed minutes per day, 0 without a prescription.
  final int minutesPrescribed;

  /// Minutes the next block would run, or null when Play is unavailable.
  final int? blockMinutes;

  /// Why Play is unavailable, empty when it is.
  final List<StartBlocker> blockers;

  /// Whether the Play button is shown.
  bool get canPlay => blockMinutes != null && blockers.isEmpty;

  /// Whether the day is finished (a happy state, not a problem).
  bool get doneForToday => blockers.contains(StartBlocker.doneForToday);

  /// Whether a parent needs to act (anything but done or playable).
  bool get needsParent => blockers.any((b) => b != StartBlocker.doneForToday);
}
