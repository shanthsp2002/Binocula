/// The sticker rules and picker, the companion tracker's milestones, rate
/// limit, welcome back and fairness to looking away, and the sticker book's
/// counts.
library;

import 'package:f3_fun/f3_fun.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('decideGrant', () {
    GrantDecision d(
            {bool on = true,
            bool completed = false,
            int attentive = 0,
            int before = 0,
            int? target = 60,
            bool had = false}) =>
        decideGrant(
            stickersOn: on,
            completed: completed,
            attentiveSeconds: attentive,
            attentiveMinutesBeforeSession: before,
            dailyTargetMinutes: target,
            hadShowedUpToday: had);

    test('finished blocks earn a sticker, showing up earns one a day', () {
      expect(d(completed: true, attentive: 1200).reason, GrantReason.finished);
      expect(d(attentive: 299).refusal, NoGrantReason.tooShort);
      expect(d(attentive: 300).reason, GrantReason.showedUp);
      expect(d(attentive: 900, had: true).refusal, NoGrantReason.showedUpToday);
    });

    test(
        'nothing once the prescription was met before the session; the crossing block still earns',
        () {
      expect(d(completed: true, attentive: 1200, before: 60).refusal,
          NoGrantReason.prescriptionMet);
      expect(d(completed: true, attentive: 1200, before: 59).reason,
          GrantReason.finished);
      expect(
          d(completed: true, attentive: 1200, before: 500, target: null).reason,
          GrantReason.finished,
          reason: 'no prescription, no cap');
      expect(d(on: false, completed: true, attentive: 1200).refusal,
          NoGrantReason.stickersOff);
    });
  });

  group('pickSticker', () {
    test(
        'is deterministic, prefers uncollected stickers and wraps when all are collected',
        () {
      final a = pickSticker('session-1', <String>{});
      expect(pickSticker('session-1', <String>{}).id, a.id);
      final collected = stickerCatalogue.map((s) => s.id).toSet()
        ..remove('moon_smile');
      expect(pickSticker('anything', collected).id, 'moon_smile');
      expect(
          stickerCatalogue.contains(
              pickSticker('x', stickerCatalogue.map((s) => s.id).toSet())),
          isTrue);
      expect(stickerCatalogue.map((s) => s.id).toSet().length,
          stickerCatalogue.length,
          reason: 'ids unique');
      expect(
          stickerCatalogue.every((s) => RegExp(r'^[a-z0-9_]+$').hasMatch(s.id)),
          isTrue);
      expect(fnv1a(''), 0x811c9dc5);
      expect(fnv1a('a'), 0xe40c292c);
    });
  });

  group('CompanionTracker', () {
    test(
        'cheers at quarter, half, three quarters, nearly done and finished, measured in attentive seconds',
        () {
      final t = CompanionTracker(plannedMinutes: 20, reducedMotion: false);
      expect(t.start().kind, CueKind.greet);
      final cues = <(int, CueKind)>[];
      var wall = DateTime.utc(2027, 1, 12, 15);
      for (var i = 0; i < 1200; i++) {
        wall = wall.add(const Duration(seconds: 1));
        // The first 100 ticks are inattentive: no progress, no cue.
        final c = t.tick(attentive: i < 100 ? false : null, wall: wall);
        if (c != null) cues.add((t.attentiveSeconds, c.kind));
      }
      expect(t.attentiveSeconds, 1100);
      expect(cues, [
        (300, CueKind.quarter),
        (600, CueKind.half),
        (900, CueKind.threeQuarters),
        (1080, CueKind.nearlyDone)
      ]);
      final end = t.end(completed: true);
      expect(end.kind, CueKind.finished);
      expect(end.durationMs, 4000);
      expect(t.tick(attentive: true, wall: wall), isNull,
          reason: 'nothing after the end');
    });

    test('a short block drops milestones that would flash too close together',
        () {
      final t = CompanionTracker(plannedMinutes: 2, reducedMotion: true);
      final kinds = <CueKind>[];
      var wall = DateTime.utc(2027, 1, 12, 15);
      for (var i = 0; i < 120; i++) {
        wall = wall.add(const Duration(seconds: 1));
        final c = t.tick(attentive: true, wall: wall);
        if (c != null) kinds.add(c.kind);
      }
      // Quarter at 30 s and three quarters at 90 s; half (60 s) and
      // nearly-done (108 s) fall inside the 60-second gap and are skipped.
      expect(kinds, [CueKind.quarter, CueKind.threeQuarters]);
      expect(t.end(completed: false).kind, CueKind.goodbye);
      expect(
          const CompanionCue(CueKind.half,
                  attentiveSeconds: 0, reducedMotion: true)
              .durationMs,
          1200);
    });

    test(
        'a wall-clock gap between ticks is a resume: welcome back, nothing about the pause',
        () {
      final t = CompanionTracker(plannedMinutes: 20, reducedMotion: false);
      var wall = DateTime.utc(2027, 1, 12, 15);
      t.tick(attentive: true, wall: wall);
      wall = wall.add(const Duration(seconds: 1));
      expect(t.tick(attentive: true, wall: wall), isNull);
      wall = wall.add(const Duration(seconds: 90));
      final c = t.tick(attentive: true, wall: wall)!;
      expect(c.kind, CueKind.welcomeBack);
      expect(t.attentiveSeconds, 3);
    });
  });

  group('StickerBook', () {
    test('counts total, distinct, days this week and the run', () async {
      final book = StickerBook(MemoryStore());
      const child = 'c1';
      StickerGrant g(String id, String date,
              [GrantReason r = GrantReason.finished]) =>
          StickerGrant(
              stickerId: id,
              sessionId: 's-$date-$id',
              date: date,
              reason: r,
              grantedAt: '${date}T17:00:00.000Z');
      await book.add(child, g('fox_wave', '2027-01-10'));
      await book.add(child, g('rocket_blue', '2027-01-11'));
      await book.add(child, g('fox_wave', '2027-01-11', GrantReason.showedUp));
      await book.add(child, g('whale_spout', '2027-01-12'));
      expect(await book.hadShowedUp(child, '2027-01-11'), isTrue);
      expect(await book.hadShowedUp(child, '2027-01-12'), isFalse);
      expect(await book.collected(child),
          {'fox_wave', 'rocket_blue', 'whale_spout'});
      final s = await book.summary(child, '2027-01-12');
      expect(s.total, 4);
      expect(s.distinct, 3);
      expect(s.daysThisWeek, 3);
      expect(s.runDays, 3);
      expect(s.byTheme, {'forest': 2, 'space': 1, 'sea': 1});
      // Today without a sticker yet does not end the run.
      expect((await book.summary(child, '2027-01-13')).runDays, 3);
      expect((await book.summary(child, '2027-01-14')).runDays, 0);
      expect((await book.summary('other', '2027-01-12')).total, 0);
      final back =
          StickerGrant.fromJson((await book.grants(child)).first.toJson());
      expect(back.stickerId, 'fox_wave');
      expect(back.reason, GrantReason.finished);
    });
  });
}
