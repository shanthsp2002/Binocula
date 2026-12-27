/// Derives a day's dose figures from ledger rows (design section 5.6,
/// `daily_summary.schema.json`).
///
/// Summaries are recomputed from events, never edited, and features never
/// write them. The rules:
///
/// - A session belongs to the local calendar date of its `SessionStarted`
///   row (`tsWall` carries the device's offset, so its first ten characters
///   are that date).
/// - `elapsedSeconds` is the number of `SessionTick` rows (one per second in
///   `playing`).
/// - `attentiveSeconds` counts ticks whose `attentive` is not `false`
///   (null means no sensor and is counted, requirement A2).
/// - `pausedSeconds` sums `SessionResumed.pausedForMs`, so an unresumed pause
///   that ended the block is not counted as paused time.
/// - `blocks` counts `SessionStarted`; `pauseCount` counts `SessionPaused`.
/// - Contrast bounds come from ticks; `distanceInRangeFraction` from ticks
///   with a non-null `distanceInRange`, or null if there were none.
/// - `adverseEvents` counts `AdverseEventReported` rows inside the child's
///   sessions on that day, plus sessionless ones on that day (a device with
///   several children cannot attribute those; they are counted for each).
library;

import 'package:binocula_kit/binocula_kit.dart';

import 'ledger.dart';

/// A computed daily summary (`daily_summary.schema.json`).
final class DailySummary {
  /// Creates a summary.
  const DailySummary({
    required this.childId,
    required this.date,
    required this.prescribedSeconds,
    required this.attentiveSeconds,
    required this.elapsedSeconds,
    required this.pausedSeconds,
    required this.blocks,
    required this.pauseCount,
    required this.contrastMinPercent,
    required this.contrastMaxPercent,
    required this.distanceInRangeFraction,
    required this.adverseEvents,
    required this.computedAt,
    required this.lastLedgerSeq,
  });

  /// The child.
  final String childId;

  /// `YYYY-MM-DD`.
  final String date;

  /// Prescription's daily minutes times 60.
  final int prescribedSeconds;

  /// Dose: seconds in `playing` counted as attentive.
  final int attentiveSeconds;

  /// Seconds in `playing`.
  final int elapsedSeconds;

  /// Seconds paused and then resumed.
  final int pausedSeconds;

  /// Number of blocks started.
  final int blocks;

  /// Number of pauses.
  final int pauseCount;

  /// Lowest fellow-eye contrast seen in a tick, or null if no ticks.
  final num? contrastMinPercent;

  /// Highest fellow-eye contrast seen in a tick, or null if no ticks.
  final num? contrastMaxPercent;

  /// Fraction of distance-measured ticks that were in range, or null.
  final double? distanceInRangeFraction;

  /// Adverse events reported that day.
  final int adverseEvents;

  /// When this summary was computed (timestamp string).
  final String computedAt;

  /// The last ledger row included.
  final int lastLedgerSeq;

  /// JSON form matching the schema (optional fields omitted when null).
  Map<String, Object?> toJson() => <String, Object?>{
        'childId': childId,
        'date': date,
        'prescribedSeconds': prescribedSeconds,
        'attentiveSeconds': attentiveSeconds,
        'elapsedSeconds': elapsedSeconds,
        'pausedSeconds': pausedSeconds,
        'blocks': blocks,
        'pauseCount': pauseCount,
        if (contrastMinPercent != null)
          'contrastMinPercent': contrastMinPercent,
        if (contrastMaxPercent != null)
          'contrastMaxPercent': contrastMaxPercent,
        'distanceInRangeFraction': distanceInRangeFraction,
        'adverseEvents': adverseEvents,
        'computedAt': computedAt,
        'lastLedgerSeq': lastLedgerSeq,
      };
}

/// Computes the summary of [childId] on [date] from [events] (any order;
/// sorted by `seq` here).
DailySummary computeDailySummary({
  required List<LedgerEvent> events,
  required String childId,
  required String date,
  required int prescribedSeconds,
  required String computedAt,
}) {
  final sorted = List<LedgerEvent>.of(events)
    ..sort((a, b) => a.seq.compareTo(b.seq));
  // Sessions of this child that started on this date.
  final sessions = <String>{};
  for (final e in sorted) {
    if (e.type == EventType.sessionStarted &&
        e.sessionId != null &&
        e.payload['childId'] == childId &&
        e.tsWall.substring(0, 10) == date) {
      sessions.add(e.sessionId!);
    }
  }
  var attentive = 0,
      elapsed = 0,
      pausedMs = 0,
      blocks = 0,
      pauses = 0,
      adverse = 0;
  num? cMin, cMax;
  var distanceSamples = 0, distanceInRange = 0;
  var lastSeq = 0;
  for (final e in sorted) {
    lastSeq = e.seq;
    final inSession = e.sessionId != null && sessions.contains(e.sessionId);
    if (e.type == EventType.adverseEventReported &&
        (inSession ||
            (e.sessionId == null && e.tsWall.substring(0, 10) == date))) {
      adverse += 1;
    }
    if (!inSession) continue;
    final p = e.payload;
    switch (e.type) {
      case EventType.sessionStarted:
        blocks += 1;
      case EventType.sessionTick:
        elapsed += 1;
        if (p['attentive'] != false) attentive += 1;
        final c = p['contrastPercent'] as num;
        cMin = cMin == null ? c : (c < cMin ? c : cMin);
        cMax = cMax == null ? c : (c > cMax ? c : cMax);
        final inRange = p['distanceInRange'];
        if (inRange is bool) {
          distanceSamples += 1;
          if (inRange) distanceInRange += 1;
        }
      case EventType.sessionPaused:
        pauses += 1;
      case EventType.sessionResumed:
        pausedMs += p['pausedForMs'] as int;
      default:
        break;
    }
  }
  return DailySummary(
    childId: childId,
    date: date,
    prescribedSeconds: prescribedSeconds,
    attentiveSeconds: attentive,
    elapsedSeconds: elapsed,
    pausedSeconds: pausedMs ~/ 1000,
    blocks: blocks,
    pauseCount: pauses,
    contrastMinPercent: cMin,
    contrastMaxPercent: cMax,
    distanceInRangeFraction:
        distanceSamples == 0 ? null : distanceInRange / distanceSamples,
    adverseEvents: adverse,
    computedAt: computedAt,
    lastLedgerSeq: lastSeq,
  );
}
