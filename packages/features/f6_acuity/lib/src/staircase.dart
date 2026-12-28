/// The test protocol for one eye: a quick single-symbol descent to find
/// the region of threshold, then full lines scored letter by letter in
/// the ETDRS manner. Deterministic given its random source, so the tests
/// can run thousands of simulated children.
///
/// Phase 1 shows one symbol per line from 6/60 downwards while the child
/// matches it. The first miss ends the phase. Phase 2 starts one line
/// above that miss and shows five symbols a line, descending while at
/// least three of five are matched. The score is the logMAR of the line
/// above the first full line less 0.02 for every symbol matched in phase 2,
/// which equals the standard letter-by-letter score when the lines above
/// are taken as read.
library;

import 'dart:math';

import 'optotypes.dart';

/// Which eye.
enum Eye {
  /// Left.
  left,

  /// Right.
  right;

  /// The other one.
  Eye get other => this == Eye.left ? Eye.right : Eye.left;
}

/// One presentation the shell draws and the proctor answers.
final class Presentation {
  /// Creates a presentation.
  const Presentation(this.index, this.spec);

  /// Zero-based count in this eye's test.
  final int index;

  /// What to draw.
  final OptotypeSpec spec;
}

/// One answered symbol.
final class Trial {
  /// Creates a trial.
  const Trial({
    required this.logMar,
    required this.shown,
    required this.chosen,
    required this.phase,
  });

  /// The line.
  final double logMar;

  /// What was shown.
  final String shown;

  /// What the child matched.
  final String chosen;

  /// 1 or 2.
  final int phase;

  /// Correct.
  bool get correct => shown == chosen;
}

/// The result for one eye.
final class EyeResult {
  /// Creates a result.
  const EyeResult({
    required this.eye,
    required this.logMar,
    required this.trials,
    required this.correct,
    required this.floorLogMar,
    required this.floorReached,
    required this.unable,
  });

  /// Parses [toJson].
  factory EyeResult.fromJson(Map<String, Object?> j) => EyeResult(
        eye: Eye.values.byName(j['eye']! as String),
        logMar: (j['logMar'] as num?)?.toDouble(),
        trials: j['trials']! as int,
        correct: j['correct']! as int,
        floorLogMar: (j['floorLogMar']! as num).toDouble(),
        floorReached: j['floorReached']! as bool,
        unable: j['unable']! as bool,
      );

  /// Which eye.
  final Eye eye;

  /// The score, or null when [unable].
  final double? logMar;

  /// Symbols shown.
  final int trials;

  /// Symbols matched.
  final int correct;

  /// The smallest line this screen could show at this distance.
  final double floorLogMar;

  /// The child read the floor line; true acuity may be better.
  final bool floorReached;

  /// The child could not match the largest symbol: no score.
  final bool unable;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'eye': eye.name,
        'logMar': logMar,
        'trials': trials,
        'correct': correct,
        'floorLogMar': floorLogMar,
        'floorReached': floorReached,
        'unable': unable,
      };
}

/// The protocol for one eye.
final class EyeTest {
  /// Creates a test of [eye] with [set] at [pxPerDeg]. [random] orders the
  /// symbols; pass a seeded one in tests.
  EyeTest(
    this.eye, {
    required this.set,
    required this.pxPerDeg,
    this.crowded = true,
    Random? random,
  })  : floorLogMar = floorLogMarFor(pxPerDeg),
        _random = random ?? Random();

  /// Which eye.
  final Eye eye;

  /// Symbols.
  final SymbolSet set;

  /// Pixels per degree at the test distance.
  final double pxPerDeg;

  /// Crowding bars on.
  final bool crowded;

  /// Smallest line this screen can show.
  final double floorLogMar;

  final Random _random;
  final List<Trial> _trials = <Trial>[];
  double _line = maxLogMar;
  int _phase = 1;
  List<String> _pending = <String>[];
  int _pendingAt = 0;
  int _lineCorrect = 0;
  double? _phase2Start;
  int _phase2Correct = 0;
  bool _done = false;
  bool _unable = false;
  bool _floorReached = false;

  /// Answered trials so far.
  List<Trial> get trials => List.unmodifiable(_trials);

  /// True once a result is available.
  bool get done => _done;

  /// Current line.
  double get line => _line;

  /// Current phase, 1 or 2.
  int get phase => _phase;

  /// The next symbol to show, or null when done. Call once per answer.
  Presentation? next() {
    if (_done) return null;
    if (_pendingAt >= _pending.length) {
      _pending = _phase == 1 ? [_pick()] : _lineOf(symbolsPerLine);
      _pendingAt = 0;
      _lineCorrect = 0;
    }
    final symbol = _pending[_pendingAt];
    return Presentation(_trials.length,
        specFor([symbol], set, _round(_line), pxPerDeg, crowded: crowded));
  }

  /// The full line as the shell may draw it (phase 2), for a chart-like
  /// layout; the child still answers one symbol at a time via [answer].
  List<String> get currentLine => List.unmodifiable(_pending);

  /// Records the child's match for the symbol [next] returned.
  Trial answer(String chosen) {
    if (_done) throw StateError('test is complete');
    if (_pendingAt >= _pending.length) {
      throw StateError('call next() before answer()');
    }
    final shown = _pending[_pendingAt++];
    final trial = Trial(
        logMar: _round(_line), shown: shown, chosen: chosen, phase: _phase);
    _trials.add(trial);
    if (trial.correct) _lineCorrect++;
    if (_phase == 1) {
      _afterPhase1(trial.correct);
    } else {
      if (trial.correct) _phase2Correct++;
      if (_pendingAt >= _pending.length) _afterPhase2Line();
    }
    return trial;
  }

  void _afterPhase1(bool correct) {
    if (!correct) {
      if (_line >= maxLogMar - 1e-9) {
        _unable = true;
        _done = true;
        return;
      }
      _startPhase2(_line + lineStep);
      return;
    }
    if (_line <= floorLogMar + 1e-9) {
      _startPhase2(floorLogMar);
      return;
    }
    _line -= lineStep;
  }

  void _startPhase2(double startLine) {
    _phase = 2;
    _phase2Start = _round(startLine);
    _line = _phase2Start!;
    _pending = <String>[];
    _pendingAt = 0;
  }

  void _afterPhase2Line() {
    final passed = _lineCorrect >= (symbolsPerLine + 1) ~/ 2;
    if (_line <= floorLogMar + 1e-9) {
      _floorReached = passed;
      _done = true;
      return;
    }
    if (!passed) {
      _done = true;
      return;
    }
    _line -= lineStep;
  }

  /// The result; only valid when [done].
  EyeResult get result {
    if (!_done) throw StateError('test not complete');
    double? score;
    if (!_unable) {
      score = _phase2Start! + lineStep - perSymbolLogMar * _phase2Correct;
      score = _round2(score);
    }
    return EyeResult(
      eye: eye,
      logMar: score,
      trials: _trials.length,
      correct: _trials.where((t) => t.correct).length,
      floorLogMar: floorLogMar,
      floorReached: _floorReached,
      unable: _unable,
    );
  }

  String _pick() => set.symbols[_random.nextInt(set.symbols.length)];

  /// Five symbols with no immediate repeat and every symbol at least once.
  List<String> _lineOf(int n) {
    final pool = List<String>.of(set.symbols)..shuffle(_random);
    final out = <String>[...pool];
    while (out.length < n) {
      var s = _pick();
      while (s == out.last) {
        s = _pick();
      }
      out.add(s);
    }
    return out.take(n).toList();
  }

  static double _round(double v) => double.parse(v.toStringAsFixed(1));
  static double _round2(double v) => double.parse(v.toStringAsFixed(2));
}
