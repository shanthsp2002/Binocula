/// The feature: age gate, session events, levels, the vignette and the
/// session-end card.
library;

import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f9_games/f9_games.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late FakeContext context;
  late FakeRegistry registry;
  late F9GamesFeature f9;

  setUp(() {
    context = FakeContext(MemoryStore(), FixedClock(DateTime.utc(2027, 1, 12)));
    registry = FakeRegistry();
    f9 = F9GamesFeature(childAgeYears: 8, random: Random(3));
    f9.register(registry, context);
  });

  void startSession({String id = 's1', int contrast = 20}) =>
      registry.deliver(Delivered(EventType.sessionStarted,
          {'childId': 'c', 'fellowContrastPercent': contrast},
          tsWall: '2027-01-12T15:00:00Z', sessionId: id));

  void endSession() => registry.deliver(Delivered(
      EventType.sessionEnded, {'endReason': 'completed'},
      tsWall: '2027-01-12T15:20:00Z', sessionId: 's1'));

  test('subscribes to the session events and offers games from seven', () {
    expect(registry.handlers.keys,
        containsAll([EventType.sessionStarted, EventType.sessionEnded]));
    expect(f9.available, isTrue);
    expect(
        f9.games.map((g) => g.id), ['balloon_pop', 'star_path', 'fish_feed']);
    final young = F9GamesFeature(childAgeYears: 6);
    expect(young.available, isFalse);
    expect(young.games, isEmpty);
  });

  test('a game runs only inside a session, at the session contrast', () async {
    expect(await f9.startGame('balloon_pop'), isNull, reason: 'no session');
    startSession(contrast: 35);
    expect(await f9.startGame('nope'), isNull);
    final p = (await f9.startGame('balloon_pop'))!;
    expect(p.fellowContrast, closeTo(0.35, 1e-9));
    expect(await f9.startGame('fish_feed'), isNull, reason: 'one at a time');
    final r = p.startRound();
    expect(r.elements.singleWhere((e) => e.role == 'cursor').contrast,
        closeTo(0.35, 1e-9));
    expect(r.elements.first.sizePx, isNotNull);
    expect(registry.vignette.isActive, isTrue);
    p.endRound(const RoundResult(
        hits: 6, misses: 0, hazardsHit: 0, durationMs: 45000));
    final s = (await f9.endGame())!;
    expect(s.finalLevel, 2);
    expect(context.store.values['level.balloon_pop'], '2');
    expect(await f9.endGame(), isNull);
    // The next game of the same kind resumes at the saved level.
    final again = (await f9.startGame('balloon_pop'))!;
    expect(again.difficulty.level, 2);
    await f9.endGame();
    final card = f9.sessionEndCard();
    expect(card.played, hasLength(2));
    expect(card.unvalidatedNotice, isTrue);
    expect(card.suggestDifficultyReport, isFalse);
    expect(context.logger.lines.where((l) => l.startsWith('I game started')),
        hasLength(2));
  });

  test('struggling at the easiest level suggests the difficulty report',
      () async {
    startSession();
    final p = (await f9.startGame('fish_feed'))!;
    for (var i = 0; i < 3; i++) {
      p.startRound();
      p.endRound(const RoundResult(
          hits: 1, misses: 5, hazardsHit: 0, durationMs: 45000));
    }
    await f9.endGame();
    expect(f9.sessionEndCard().suggestDifficultyReport, isTrue);
  });

  test(
      'a session ending mid-game closes it, disables the vignette and records history',
      () async {
    startSession();
    final p = (await f9.startGame('star_path'))!;
    p.startRound();
    expect(registry.vignette.isActive, isTrue);
    endSession();
    await settle();
    expect(registry.vignette.isActive, isFalse);
    expect(f9.play, isNull);
    expect(f9.inSession, isFalse);
    expect(f9.sessionEndCard().played.single.gameId, 'star_path');
    final h = await f9.history();
    expect(h, hasLength(1));
    expect(h.single.single.gameId, 'star_path');
    // A second session with two games goes in front.
    startSession(id: 's2');
    await f9.startGame('balloon_pop');
    await f9.endGame();
    await f9.startGame('fish_feed');
    await f9.endGame();
    endSession();
    await settle();
    final h2 = await f9.history();
    expect(h2.map((s) => s.length), [2, 1]);
    // A session without games adds nothing.
    startSession(id: 's3');
    expect(f9.sessionEndCard().played, isEmpty);
    endSession();
    await settle();
    expect(await f9.history(), hasLength(2));
  });
}
