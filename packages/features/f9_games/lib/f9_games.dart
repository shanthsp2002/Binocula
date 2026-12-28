/// Feature F9, Binocular Games: short dichoptic mini-games inside a Core
/// therapy session, offered alongside video for children of seven and up
/// (design section 6, F9; requirement D6).
///
/// What it does:
/// - Offers games built to the binocular construction rule: every game
///   draws something the player needs to the amblyopic eye at full
///   contrast and something they need to the fellow eye at the Core's
///   fellow-eye contrast, so neither eye alone can win. The rule is
///   checked in code; a game that fails it is never offered.
/// - Adapts its own difficulty (size, speed, counts) to the child's
///   performance. It never changes contrast: when a child struggles at the
///   easiest level, it points the parent to the Core's difficulty report,
///   the one path that lowers the dose, and that only within the ramp
///   rules the clinician set.
/// - Runs inside the Core session, so every second is ledgered as dose by
///   the Core like video; the session's own contrast comes from the
///   `SessionStarted` event.
/// - Uses the vignette stage during rounds and copes when the engine
///   drops it.
/// - Fills the session-end slot with the games played and remembers them.
///
/// What it does not do: count as proven therapy. Every built-in game is
/// marked unvalidated until its efficacy study reports (D6), and the
/// session-end card says so.
library;

import 'dart:convert';
import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';

import 'src/difficulty.dart';
import 'src/games.dart';
import 'src/play.dart';

export 'src/difficulty.dart';
export 'src/games.dart';
export 'src/play.dart';

/// Storage schema version: 1 = key-value `level.<gameId>`, `history`.
const int f9SchemaVersion = 1;

/// Most sessions kept in history.
const int historyLimit = 30;

/// What the session-end slot shows.
final class GamesSessionEndCard {
  /// Creates a card.
  const GamesSessionEndCard({
    required this.played,
    required this.unvalidatedNotice,
    required this.suggestDifficultyReport,
  });

  /// Games played this session.
  final List<GameSummary> played;

  /// True when any game played is not yet validated (always, today).
  final bool unvalidatedNotice;

  /// Show the parent the Core's difficulty report.
  final bool suggestDifficultyReport;
}

/// The feature.
final class F9GamesFeature implements Feature {
  /// Creates the feature for a child of [childAgeYears]; [random] seeds
  /// placements in tests.
  F9GamesFeature({required this.childAgeYears, Random? random})
      : _random = random;

  /// Child's age; games need seven.
  final int childAgeYears;

  final Random? _random;
  FeatureRegistry? _registry;
  FeatureContext? _context;
  String? _sessionId;
  double? _fellowContrast;
  GamePlay? _play;
  final List<GameSummary> _thisSession = <GameSummary>[];

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f9_games',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Games',
        description:
            'Short dichoptic mini-games that reuse the engine, with a performance-aware contrast policy, offered alongside video.',
        extensionPoints: {
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotSessionEnd,
          ExtensionPoint.eventSubscribe,
          ExtensionPoint.stageHandle,
        },
        publishes: const <EventType>{},
        subscribes: {EventType.sessionStarted, EventType.sessionEnded},
        stages: {StageId.vignette},
        capabilitiesProvided: const <Capability>{},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: true,
        childFacing: true,
        schemaVersion: f9SchemaVersion,
      );

  /// Version 1 is key-value only; nothing to create.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _registry = registry;
    _context = context;
    registry
      ..on(EventType.sessionStarted, _onSessionStarted)
      ..on(EventType.sessionEnded, _onSessionEnded);
  }

  /// True when games may be offered to this child.
  bool get available => childAgeYears >= gamesMinAgeYears;

  /// Games to offer: none under seven, and only those that pass the
  /// construction rule.
  List<GameSpec> get games => available
      ? builtInGames.where((g) => checkConstruction(g).isEmpty).toList()
      : const <GameSpec>[];

  /// True while a Core session is running.
  bool get inSession => _sessionId != null;

  /// The game in play, or null.
  GamePlay? get play => _play;

  /// Starts [gameId] inside the running session, at the child's saved
  /// level. Null when not available, not in a session, unknown, or a game
  /// is already in play.
  Future<GamePlay?> startGame(String gameId) async {
    if (!available || _sessionId == null || _play != null) return null;
    final spec = gameById(gameId);
    if (spec == null || checkConstruction(spec).isNotEmpty) return null;
    final saved =
        int.tryParse(await _context!.store.get('level.$gameId') ?? '');
    _play = GamePlay(
      spec,
      fellowContrast: _fellowContrast ?? 1.0,
      geometry: _context!.geometry,
      vignette: _registry!.stage(StageId.vignette),
      difficulty: DifficultyTracker(level: saved ?? minLevel),
      random: _random,
    );
    _context!.logger.info('game started', fields: <String, Object?>{
      'game': gameId,
      'level': _play!.difficulty.level,
      'fellowContrast': _fellowContrast,
    });
    return _play;
  }

  /// Ends the game in play, saving its level and summary.
  Future<GameSummary?> endGame() async {
    final p = _play;
    if (p == null) return null;
    if (p.current != null) p.vignette?.disable();
    _play = null;
    final s = p.summary;
    _thisSession.add(s);
    await _context!.store.set('level.${s.gameId}', s.finalLevel.toString());
    return s;
  }

  /// The session-end slot for the session just ended (or in progress).
  GamesSessionEndCard sessionEndCard() => GamesSessionEndCard(
        played: List.unmodifiable(_thisSession),
        unvalidatedNotice: _thisSession.any(
            (s) => gameById(s.gameId)?.efficacy == EfficacyStatus.unvalidated),
        suggestDifficultyReport:
            _thisSession.any((s) => s.suggestDifficultyReport),
      );

  /// Past sessions' games, most recent first.
  Future<List<List<GameSummary>>> history() async {
    final t = await _context!.store.get('history');
    if (t == null) return const [];
    return (jsonDecode(t) as List)
        .map((s) => (s as List)
            .map(
                (g) => GameSummary.fromJson((g as Map).cast<String, Object?>()))
            .toList())
        .toList();
  }

  void _onSessionStarted(KitEvent e) {
    if (e is! EventEnvelope) return;
    final env = e as EventEnvelope;
    _sessionId = env.sessionId;
    _fellowContrast =
        ((env.payload['fellowContrastPercent'] as num?) ?? 100) / 100.0;
    _thisSession.clear();
  }

  void _onSessionEnded(KitEvent e) {
    if (_play != null) {
      // The Core ended the block mid-game: close it like any other game.
      final p = _play!;
      if (p.current != null) p.vignette?.disable();
      _play = null;
      _thisSession.add(p.summary);
      _context!.store.set('level.${p.spec.id}', p.difficulty.level.toString());
    }
    _sessionId = null;
    if (_thisSession.isNotEmpty) {
      final snapshot = _thisSession.map((s) => s.toJson()).toList();
      history().then((h) {
        final next = [
          snapshot,
          ...h.map((s) => s.map((g) => g.toJson()).toList())
        ].take(historyLimit).toList();
        return _context!.store.set('history', jsonEncode(next));
      });
    }
  }

  @override
  Future<void> dispose() async {}
}
