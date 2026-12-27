/// The dashboard figures (requirement A4) and the adherence escalation rule
/// (A5): everything the Parent Home card shows, computed from the adherence
/// book and the prescription summary, nothing else.
library;

import 'package:binocula_kit/binocula_kit.dart';

import 'adherence.dart';

/// Attentive minutes over the last 14 days below this share of the target
/// suggests telling the clinician (A5: "under 50 percent for two weeks").
const double escalationFraction = 0.5;

/// Days of history the escalation rule looks at.
const int escalationWindowDays = 14;

/// What the card shows.
final class DashboardSnapshot {
  /// Creates a snapshot.
  const DashboardSnapshot({
    required this.today,
    required this.todayMinutes,
    required this.dailyTargetMinutes,
    required this.weekMinutes,
    required this.weeklyTargetMinutes,
    required this.last7Days,
    required this.streakDays,
    required this.nextFollowUp,
    required this.daysToFollowUp,
    required this.followUpOverdue,
    required this.escalationSuggested,
    required this.openPauseCount,
    required this.prescriptionSource,
  });

  /// `YYYY-MM-DD`.
  final String today;

  /// Attentive minutes today.
  final int todayMinutes;

  /// Prescribed minutes per day (0 without a prescription).
  final int dailyTargetMinutes;

  /// Attentive minutes over the last 7 days including today.
  final int weekMinutes;

  /// Prescribed minutes per week (0 without a prescription).
  final int weeklyTargetMinutes;

  /// Per-day totals for the bar chart, oldest first.
  final List<DayTotals> last7Days;

  /// Streak of days at target.
  final int streakDays;

  /// Next follow-up date, or null.
  final String? nextFollowUp;

  /// Days until [nextFollowUp]; negative when past.
  final int? daysToFollowUp;

  /// True when a follow-up is past its grace period (therapy will pause).
  final bool followUpOverdue;

  /// True when the 14-day adherence is under [escalationFraction].
  final bool escalationSuggested;

  /// Open safety pauses the feature knows of.
  final int openPauseCount;

  /// `local`, `clinician`, or null without a prescription.
  final String? prescriptionSource;

  /// Week progress 0 to 1 (0 without a target).
  double get weekFraction => weeklyTargetMinutes == 0
      ? 0
      : (weekMinutes / weeklyTargetMinutes).clamp(0.0, 1.0);

  /// Today's progress 0 to 1.
  double get todayFraction => dailyTargetMinutes == 0
      ? 0
      : (todayMinutes / dailyTargetMinutes).clamp(0.0, 1.0);
}

/// Builds the snapshot for [today].
Future<DashboardSnapshot> buildDashboard({
  required AdherenceBook book,
  required PrescriptionSummary? prescription,
  required String today,
  required int openPauseCount,
}) async {
  final week = await book.range(today, 7);
  final fortnight = await book.range(today, escalationWindowDays);
  final daily = prescription?.dailyMinutes ?? 0;
  final weeklyTarget = prescription?.weeklyMinutes ?? 0;
  final weekMinutes = week.fold(0, (n, d) => n + d.attentiveMinutes);
  final fortnightTarget = weeklyTarget * 2;

  String? next;
  int? daysTo;
  var overdue = false;
  if (prescription != null) {
    final t = DateTime.parse(today);
    final upcoming = prescription.followUps
        .map(DateTime.parse)
        .where((d) => !d.isBefore(t))
        .toList()
      ..sort();
    final past = prescription.followUps
        .map(DateTime.parse)
        .where((d) => d.isBefore(t))
        .toList()
      ..sort();
    final chosen = upcoming.isNotEmpty
        ? upcoming.first
        : (past.isNotEmpty ? past.last : null);
    if (chosen != null) {
      next = formatDay(chosen);
      daysTo = chosen.difference(t).inDays;
    }
    overdue = past.any((d) =>
        t.isAfter(d.add(Duration(days: prescription.followUpGraceDays))));
  }

  // Escalation needs a full window of history under a target; a course that
  // started less than 14 days ago is judged from its start.
  var escalation = false;
  if (prescription != null && fortnightTarget > 0) {
    final start = DateTime.parse(prescription.validFrom);
    final daysSinceStart = DateTime.parse(today).difference(start).inDays + 1;
    final windowDays = daysSinceStart.clamp(1, escalationWindowDays);
    final target =
        prescription.dailyMinutes * prescription.daysPerWeek * windowDays / 7;
    final observed = fortnight
        .sublist(fortnight.length - windowDays)
        .fold(0, (n, d) => n + d.attentiveMinutes);
    escalation = windowDays >= escalationWindowDays &&
        observed < escalationFraction * target;
  }

  return DashboardSnapshot(
    today: today,
    todayMinutes: week.last.attentiveMinutes,
    dailyTargetMinutes: daily,
    weekMinutes: weekMinutes,
    weeklyTargetMinutes: weeklyTarget,
    last7Days: week,
    streakDays: daily == 0 ? 0 : await book.streak(today, daily),
    nextFollowUp: next,
    daysToFollowUp: daysTo,
    followUpOverdue: overdue,
    escalationSuggested: escalation,
    openPauseCount: openPauseCount,
    prescriptionSource: prescription?.source,
  );
}
