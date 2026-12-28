/// Planning a day (app-shell-plan.md, workstream C): may therapy run, how
/// long the next block is, and today's contrast. The decisions are the
/// Core's (`checkTherapyGate`, `planBlockMinutes`, `nextContrast`); this
/// module gathers their inputs from the ledger and stores and persists the
/// contrast decision so it is made at most once a day.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';

import 'bootstrap.dart';

/// What today looks like.
final class DayPlan {
  /// Creates a plan.
  const DayPlan({
    required this.date,
    required this.gate,
    required this.prescription,
    required this.summary,
    required this.nextBlockMinutes,
    required this.contrast,
  });

  /// The day.
  final String date;

  /// Whether therapy may run and why not.
  final TherapyGateResult gate;

  /// The prescription in force, or null.
  final Prescription? prescription;

  /// Today's dose so far from the ledger.
  final DailySummary? summary;

  /// Minutes for the next block, or null when the day is done or blocked.
  final int? nextBlockMinutes;

  /// Today's contrast, or null without a prescription.
  final ContrastState? contrast;

  /// True when a block can start now.
  bool get canStart =>
      gate.allowed && nextBlockMinutes != null && contrast != null;
}

/// Plans days for the bound child.
final class DayPlanner {
  /// Creates a planner over [runtime].
  DayPlanner(this.runtime);

  /// The booted Core.
  final AppRuntime runtime;

  /// Plans [date] (default today). Decides and records today's contrast
  /// when no decision exists yet. Flushes the ledger first: it batches
  /// writes, and the dose counted here must include the block that just
  /// ended.
  Future<DayPlan> plan({String? date}) async {
    await runtime.ledger.flush();
    final child = runtime.child;
    if (child == null) throw StateError('bind a child first');
    final today = date ?? runtime.today();
    final rx = runtime.prescriptions.currentFor(child.id, today);
    final gate = checkTherapyGate(
      childId: child.id,
      today: today,
      prescription: rx,
      pauses: runtime.pauses!,
      deviceTherapyAllowed: runtime.deviceGeometry.therapyAllowed,
    );
    if (rx == null) {
      return DayPlan(
          date: today,
          gate: gate,
          prescription: null,
          summary: null,
          nextBlockMinutes: null,
          contrast: null);
    }
    final events = runtime.ledger.allEvents();
    final now = runtime.config.clock.now().toUtc().toIso8601String();
    final summary = computeDailySummary(
      events: events,
      childId: child.id,
      date: today,
      prescribedSeconds: rx.dailyMinutes * 60,
      computedAt: now,
    );
    return DayPlan(
      date: today,
      gate: gate,
      prescription: rx,
      summary: summary,
      nextBlockMinutes: planBlockMinutes(
          prescription: rx, attentiveSecondsToday: summary.attentiveSeconds),
      contrast: _contrastFor(child, rx, today, events, now),
    );
  }

  /// Today's stored decision, or a new one from the ramp with inputs drawn
  /// from the ledger: yesterday's attentive seconds, whether any symptom
  /// was reported since the last decision (the parent's one-tap report is
  /// the "difficulty" the ramp steps down for), and whether the policy
  /// changed. A change is ledgered as `ContrastChanged`.
  ContrastState _contrastFor(ChildProfile child, Prescription rx, String today,
      List<LedgerEvent> events, String now) {
    final store = runtime.contrastStates;
    final existing = store.forDate(child.id, today);
    if (existing != null) return existing.state;
    final previous = store.latestBefore(child.id, today);
    final yesterday = _previousDay(today);
    final yesterdaySummary = computeDailySummary(
      events: events,
      childId: child.id,
      date: yesterday,
      prescribedSeconds: rx.dailyMinutes * 60,
      computedAt: now,
    );
    final since = previous?.evaluatedAt;
    final difficulty = events.any((e) =>
        e.type == EventType.adverseEventReported &&
        (since == null || e.tsWall.compareTo(since) > 0));
    final policy = rx.contrastPolicy;
    final next = nextContrast(
      policy: policy,
      today: today,
      state: previous?.state,
      previousDayAttentiveSeconds:
          previous == null ? null : yesterdaySummary.attentiveSeconds,
      difficultyReported: difficulty,
      clinicianOverridePercent: null,
      policyChanged:
          previous != null && previous.policyFingerprint != policy.fingerprint,
    );
    store.save(
        child.id,
        StoredContrastState(
            state: next,
            evaluatedAt: now,
            policyFingerprint: policy.fingerprint));
    final from = previous?.state.fellowContrastPercent;
    if (from != null && from != next.fellowContrastPercent) {
      runtime.kernel.record(EventType.contrastChanged, <String, Object?>{
        'fromPercent': from,
        'toPercent': next.fellowContrastPercent,
        'reason': next.reason.name,
      });
    }
    return next;
  }

  static String _previousDay(String date) => formatDate(
      DateTime.parse('${date}T12:00:00Z').subtract(const Duration(days: 1)));
}
