/// Adherence totals: day bucketing by local date, idempotent application,
/// ranges and streaks; dashboard figures including week fraction, follow-up
/// countdown, overdue and the escalation rule.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f2_parent_home/f2_parent_home.dart';
import 'package:test/test.dart';

import 'helpers.dart';

Delivered ended(int seq, String tsWall,
        {int attentive = 900, int elapsed = 900, int paused = 0}) =>
    Delivered(
      EventType.sessionEnded,
      {
        'endReason': 'completed',
        'elapsedSeconds': elapsed,
        'attentiveSeconds': attentive,
        'pausedSeconds': paused,
        'pauseCount': paused == 0 ? 0 : 1
      },
      seq: seq,
      tsWall: tsWall,
      sessionId: 'session_$seq',
    );

void main() {
  late MemoryStore store;
  late AdherenceBook book;

  setUp(() {
    store = MemoryStore();
    book = AdherenceBook(store);
  });

  test('buckets by the local date of the event and applies each sequence once',
      () async {
    expect(
        await book
            .recordSessionEnded(ended(1, '2027-01-12T23:30:00.000+01:00')),
        isTrue);
    expect(
        await book.recordSessionEnded(ended(2, '2027-01-13T00:10:00.000+01:00',
            attentive: 600, paused: 30)),
        isTrue);
    expect(
        await book
            .recordSessionEnded(ended(2, '2027-01-13T00:10:00.000+01:00')),
        isFalse,
        reason: 'redelivery');
    expect(
        await book
            .recordSessionEnded(ended(1, '2027-01-12T23:30:00.000+01:00')),
        isFalse);
    final d12 = await book.totalsFor('2027-01-12');
    final d13 = await book.totalsFor('2027-01-13');
    expect(d12.attentiveSeconds, 900);
    expect(d12.blocks, 1);
    expect(d13.attentiveSeconds, 600);
    expect(d13.pausedSeconds, 30);
    expect((await book.totalsFor('2027-01-14')).blocks, 0);
    final range = await book.range('2027-01-13', 3);
    expect(
        range.map((d) => d.date), ['2027-01-11', '2027-01-12', '2027-01-13']);
    expect(DayTotals.fromJson(d13.toJson()).toJson(), d13.toJson());
  });

  test(
      'streak counts consecutive days at target, forgiving an unfinished today',
      () async {
    var seq = 1;
    for (final day in ['2027-01-10', '2027-01-11', '2027-01-12']) {
      await book.recordSessionEnded(
          ended(seq++, '${day}T17:00:00.000Z', attentive: 3600));
    }
    await book.recordSessionEnded(
        ended(seq++, '2027-01-13T17:00:00.000Z', attentive: 600));
    expect(await book.streak('2027-01-12', 60), 3);
    expect(await book.streak('2027-01-13', 60), 3,
        reason: 'today not yet at target does not break it');
    expect(await book.streak('2027-01-14', 60), 0, reason: 'yesterday missed');
    expect(await book.streak('2027-01-12', 10), 3);
  });

  test('dashboard figures', () async {
    var seq = 1;
    // 5 of the last 7 days at 45 minutes.
    for (final day in [
      '2027-01-14',
      '2027-01-15',
      '2027-01-16',
      '2027-01-18',
      '2027-01-20'
    ]) {
      await book.recordSessionEnded(ended(seq++, '${day}T17:00:00.000Z',
          attentive: 45 * 60, elapsed: 50 * 60));
    }
    final s = await buildDashboard(
        book: book,
        prescription: localRx(),
        today: '2027-01-20',
        openPauseCount: 1);
    expect(s.todayMinutes, 45);
    expect(s.dailyTargetMinutes, 60);
    expect(s.weekMinutes, 225);
    expect(s.weeklyTargetMinutes, 360);
    expect(s.weekFraction, closeTo(0.625, 1e-9));
    expect(s.todayFraction, closeTo(0.75, 1e-9));
    expect(s.last7Days.length, 7);
    expect(s.last7Days.first.date, '2027-01-14');
    expect(s.streakDays, 0);
    expect(s.nextFollowUp, '2027-02-07');
    expect(s.daysToFollowUp, 18);
    expect(s.followUpOverdue, isFalse);
    expect(s.openPauseCount, 1);
    expect(s.prescriptionSource, 'local');
    expect(s.escalationSuggested, isFalse, reason: 'course only 11 days old');
  });

  test('follow-up overdue and escalation after two low weeks', () async {
    var seq = 1;
    // Only one short session in the 14 days before 1 March.
    await book.recordSessionEnded(
        ended(seq++, '2027-02-20T17:00:00.000Z', attentive: 20 * 60));
    final s = await buildDashboard(
        book: book,
        prescription: localRx(),
        today: '2027-03-01',
        openPauseCount: 0);
    expect(s.followUpOverdue, isTrue,
        reason: '7 February plus 14 days grace passed');
    expect(s.nextFollowUp, '2027-04-04');
    expect(s.daysToFollowUp, 34);
    expect(s.escalationSuggested, isTrue);
    // Good adherence: no escalation.
    for (var i = 0; i < 14; i++) {
      await book.recordSessionEnded(ended(
          seq++, '${dayBefore('2027-03-15', i)}T17:00:00.000Z',
          attentive: 55 * 60));
    }
    final ok = await buildDashboard(
        book: book,
        prescription: localRx(),
        today: '2027-03-15',
        openPauseCount: 0);
    expect(ok.escalationSuggested, isFalse);
    expect(ok.weekMinutes, 7 * 55);
    expect(ok.streakDays, 0, reason: '55 is under the 60-minute daily target');
  });

  test('without a prescription the dashboard has no targets', () async {
    final s = await buildDashboard(
        book: book, prescription: null, today: '2027-01-20', openPauseCount: 0);
    expect(s.weeklyTargetMinutes, 0);
    expect(s.weekFraction, 0);
    expect(s.streakDays, 0);
    expect(s.nextFollowUp, isNull);
    expect(s.escalationSuggested, isFalse);
  });
}
