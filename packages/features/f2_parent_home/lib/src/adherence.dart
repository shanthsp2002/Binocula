/// Adherence bookkeeping (requirement A4): the per-day totals the dashboard
/// is drawn from, kept in the feature's own namespace and fed only by
/// `SessionEnded` events from the bus.
///
/// Each day is one record `day:<YYYY-MM-DD>`; the date is the local date of
/// the event's wall-clock time, the same rule the Core's daily summary uses,
/// so the independent test in `packages/integration` can compare the two
/// figure for figure. Events are applied at most once (`lastSeq`), so a
/// redelivered event cannot double-count.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// Totals for one local day.
final class DayTotals {
  /// Creates totals.
  const DayTotals({
    required this.date,
    required this.attentiveSeconds,
    required this.elapsedSeconds,
    required this.pausedSeconds,
    required this.blocks,
  });

  /// Zero totals for [date].
  const DayTotals.empty(this.date)
      : attentiveSeconds = 0,
        elapsedSeconds = 0,
        pausedSeconds = 0,
        blocks = 0;

  /// Parses the stored form.
  factory DayTotals.fromJson(Map<String, Object?> j) => DayTotals(
        date: j['date']! as String,
        attentiveSeconds: j['attentiveSeconds']! as int,
        elapsedSeconds: j['elapsedSeconds']! as int,
        pausedSeconds: j['pausedSeconds']! as int,
        blocks: j['blocks']! as int,
      );

  /// `YYYY-MM-DD`.
  final String date;

  /// Seconds counted as attentive.
  final int attentiveSeconds;

  /// Seconds of playback.
  final int elapsedSeconds;

  /// Seconds paused.
  final int pausedSeconds;

  /// Blocks ended.
  final int blocks;

  /// Attentive minutes, rounded down.
  int get attentiveMinutes => attentiveSeconds ~/ 60;

  /// This day plus one ended block.
  DayTotals plus(
          {required int attentive,
          required int elapsed,
          required int paused}) =>
      DayTotals(
        date: date,
        attentiveSeconds: attentiveSeconds + attentive,
        elapsedSeconds: elapsedSeconds + elapsed,
        pausedSeconds: pausedSeconds + paused,
        blocks: blocks + 1,
      );

  /// Stored form.
  Map<String, Object?> toJson() => <String, Object?>{
        'date': date,
        'attentiveSeconds': attentiveSeconds,
        'elapsedSeconds': elapsedSeconds,
        'pausedSeconds': pausedSeconds,
        'blocks': blocks,
      };
}

/// Formats a date as `YYYY-MM-DD`.
String formatDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The date [days] days before [date] (`YYYY-MM-DD`).
String dayBefore(String date, int days) =>
    formatDay(DateTime.parse(date).subtract(Duration(days: days)));

/// The adherence book.
final class AdherenceBook {
  /// Creates a book over the feature store.
  const AdherenceBook(this.store);

  /// Feature storage.
  final FeatureStore store;

  static String _dayKey(String date) => 'day:$date';
  static const String _lastSeqKey = 'adherence.lastSeq';

  /// Applies a `SessionEnded` envelope. Returns false if it was already
  /// applied (sequence not above the last one seen).
  Future<bool> recordSessionEnded(EventEnvelope e) async {
    final last = int.tryParse(await store.get(_lastSeqKey) ?? '') ?? -1;
    if (e.seq <= last) return false;
    final date = e.tsWall.substring(0, 10);
    final day = await totalsFor(date);
    final p = e.payload;
    await store.set(
      _dayKey(date),
      jsonEncode(day
          .plus(
            attentive: p['attentiveSeconds']! as int,
            elapsed: p['elapsedSeconds']! as int,
            paused: p['pausedSeconds']! as int,
          )
          .toJson()),
    );
    await store.set(_lastSeqKey, e.seq.toString());
    return true;
  }

  /// Totals for [date]; zeros when nothing happened.
  Future<DayTotals> totalsFor(String date) async {
    final raw = await store.get(_dayKey(date));
    return raw == null
        ? DayTotals.empty(date)
        : DayTotals.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  /// Totals for the [days] days ending at [endDate] inclusive, oldest first.
  Future<List<DayTotals>> range(String endDate, int days) async {
    final out = <DayTotals>[];
    for (var i = days - 1; i >= 0; i--) {
      out.add(await totalsFor(dayBefore(endDate, i)));
    }
    return out;
  }

  /// Consecutive days ending at [today] (or at yesterday, if today has not
  /// yet met the target) with at least [dailyMinutes] attentive minutes.
  Future<int> streak(String today, int dailyMinutes) async {
    var streak = 0;
    var date = today;
    final todayTotals = await totalsFor(today);
    if (todayTotals.attentiveMinutes < dailyMinutes) date = dayBefore(today, 1);
    while (true) {
      final t = await totalsFor(date);
      if (t.attentiveMinutes < dailyMinutes) break;
      streak++;
      date = dayBefore(date, 1);
      if (streak > 3650) break;
    }
    return streak;
  }
}
