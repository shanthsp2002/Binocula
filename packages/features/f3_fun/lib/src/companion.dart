/// The in-session companion (design section 8, principles 5, 7 and 8): a
/// small character that is glad to see the child, cheers at milestones and
/// celebrates finishing. It never nags, never reacts to looking away, and
/// says nothing about pauses except a welcome back.
///
/// [CompanionTracker] turns the session events into [CompanionCue]s. It
/// measures progress in attentive seconds (the dose), so milestones arrive
/// when the therapy is done, not when the clock says so. Cues are rate
/// limited so the overlay never flashes: at most one per
/// [minCueGapSeconds] of attentive time, finishing excepted.
library;

/// What the companion does.
enum CueKind {
  /// Session start: happy to see the child.
  greet,

  /// A quarter of the block done.
  quarter,

  /// Half done.
  half,

  /// Three quarters done.
  threeQuarters,

  /// Nearly there (90 percent).
  nearlyDone,

  /// Block finished: the big celebration.
  finished,

  /// Playback resumed after a pause.
  welcomeBack,

  /// Session ended early: a kind goodbye, no disappointment.
  goodbye,
}

/// One cue to the overlay.
final class CompanionCue {
  /// Creates a cue.
  const CompanionCue(this.kind,
      {required this.attentiveSeconds, required this.reducedMotion});

  /// What to do.
  final CueKind kind;

  /// Attentive seconds when it fired.
  final int attentiveSeconds;

  /// True when the system asks for reduced motion: the overlay plays the
  /// static variant (a pose change, no bounce or particles).
  final bool reducedMotion;

  /// Suggested duration on screen in milliseconds (the big celebration
  /// stays longer). Under reduced motion all are short.
  int get durationMs => switch (kind) {
        CueKind.finished => reducedMotion ? 2000 : 4000,
        CueKind.greet || CueKind.goodbye => 2000,
        _ => reducedMotion ? 1200 : 1800,
      };
}

/// Least attentive seconds between two cues (finishing excepted).
const int minCueGapSeconds = 60;

/// Wall-clock gap between ticks that means playback was paused.
const int pauseGapSeconds = 5;

/// Milestones as fractions of the planned block.
const List<(double, CueKind)> milestones = <(double, CueKind)>[
  (0.25, CueKind.quarter),
  (0.5, CueKind.half),
  (0.75, CueKind.threeQuarters),
  (0.9, CueKind.nearlyDone),
];

/// Per-session cue state.
final class CompanionTracker {
  /// Creates a tracker for a block of [plannedMinutes].
  CompanionTracker({required this.plannedMinutes, required this.reducedMotion});

  /// Planned block length.
  final int plannedMinutes;

  /// System reduce-motion setting at session start.
  final bool reducedMotion;

  int _attentive = 0;
  int _lastCueAt = -minCueGapSeconds;
  int _milestoneIndex = 0;
  DateTime? _lastTickWall;
  bool _ended = false;

  /// Attentive seconds so far.
  int get attentiveSeconds => _attentive;

  /// Planned seconds.
  int get plannedSeconds => plannedMinutes * 60;

  CompanionCue _cue(CueKind k) {
    _lastCueAt = _attentive;
    return CompanionCue(k,
        attentiveSeconds: _attentive, reducedMotion: reducedMotion);
  }

  /// The greeting, once.
  CompanionCue start() => _cue(CueKind.greet);

  /// Applies one tick. [attentive] null counts as attentive, as the ledger
  /// does. Returns a cue or null. A tick whose wall time is more than
  /// [pauseGapSeconds] after the previous one means playback resumed.
  CompanionCue? tick({required bool? attentive, required DateTime wall}) {
    if (_ended) return null;
    final previous = _lastTickWall;
    _lastTickWall = wall;
    final resumed = previous != null &&
        wall.difference(previous).inSeconds > pauseGapSeconds;
    if (attentive != false) _attentive++;
    if (resumed) return _cue(CueKind.welcomeBack);
    if (attentive == false) return null;
    if (_milestoneIndex >= milestones.length) return null;
    final (fraction, kind) = milestones[_milestoneIndex];
    if (_attentive < fraction * plannedSeconds) return null;
    _milestoneIndex++;
    if (_attentive - _lastCueAt < minCueGapSeconds) return null;
    return _cue(kind);
  }

  /// The session ended. [completed] picks the celebration or a kind goodbye.
  CompanionCue end({required bool completed}) {
    _ended = true;
    return _cue(completed ? CueKind.finished : CueKind.goodbye);
  }
}
