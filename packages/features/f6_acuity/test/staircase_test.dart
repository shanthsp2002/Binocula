/// The protocol against simulated children.
library;

import 'dart:math';

import 'package:f6_acuity/f6_acuity.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  const ppd = 300.0; // floor -0.3

  test('a perfect child reads to the floor; the first miss ends phase 1', () {
    final t = EyeTest(Eye.left,
        set: SymbolSet.hotv, pxPerDeg: ppd, random: Random(1));
    var shown = 0;
    while (!t.done) {
      final p = t.next()!;
      t.answer(p.spec.symbols.single);
      shown++;
    }
    final r = t.result;
    expect(r.unable, isFalse);
    expect(r.floorReached, isTrue);
    expect(r.logMar, closeTo(minLogMar, 1e-9));
    // 14 single symbols (1.0 down to -0.3) and one full line at the floor.
    expect(shown, 14 + symbolsPerLine);
    expect(r.correct, shown);
  });

  test('a child who cannot match the largest symbol gets no score', () {
    final t = EyeTest(Eye.right,
        set: SymbolSet.lea, pxPerDeg: ppd, random: Random(2));
    final p = t.next()!;
    expect(p.spec.logMar, maxLogMar);
    final others =
        SymbolSet.lea.symbols.where((s) => s != p.spec.symbols.single);
    t.answer(others.first);
    expect(t.done, isTrue);
    expect(t.result.unable, isTrue);
    expect(t.result.logMar, isNull);
    expect(t.result.trials, 1);
  });

  test('letter-by-letter scoring', () {
    // Correct singles down to 0.4, miss at 0.3 -> phase 2 starts at 0.4.
    final t = EyeTest(Eye.left,
        set: SymbolSet.hotv, pxPerDeg: ppd, random: Random(3));
    while (t.phase == 1) {
      final p = t.next()!;
      final shown = p.spec.symbols.single;
      if (p.spec.logMar <= 0.3 + 1e-9) {
        t.answer(SymbolSet.hotv.symbols.firstWhere((s) => s != shown));
      } else {
        t.answer(shown);
      }
    }
    expect(t.line, closeTo(0.4, 1e-9));
    // Full line at 0.4: 5 of 5; at 0.3: 4 of 5; at 0.2: 2 of 5 -> stop.
    void line(int correctCount) {
      final shownLine = <String>[];
      for (var i = 0; i < symbolsPerLine; i++) {
        final p = t.next()!;
        final s = p.spec.symbols.single;
        shownLine.add(s);
        t.answer(i < correctCount
            ? s
            : SymbolSet.hotv.symbols.firstWhere((x) => x != s));
      }
      expect(shownLine.toSet().length, 4,
          reason: 'every symbol appears on a line');
    }

    line(5);
    expect(t.done, isFalse);
    line(4);
    expect(t.done, isFalse);
    line(2);
    expect(t.done, isTrue);
    // 0.4 + 0.1 - 0.02 * (5 + 4 + 2) = 0.28
    expect(t.result.logMar, closeTo(0.28, 1e-9));
    expect(t.result.floorReached, isFalse);
    expect(t.result.trials, 8 + 15);
  });

  test('estimates simulated children within a line on average', () {
    final random = Random(42);
    for (final truth in [0.0, 0.2, 0.5, 0.8]) {
      final errors = <double>[];
      var unable = 0;
      for (var i = 0; i < 300; i++) {
        final child = SimulatedChild(truth, random);
        final r = runEye(
            EyeTest(Eye.left,
                set: SymbolSet.lea, pxPerDeg: ppd, random: random),
            child);
        if (r.unable) {
          unable++;
          continue;
        }
        errors.add(r.logMar! - truth);
      }
      final mean = errors.reduce((a, b) => a + b) / errors.length;
      final absSorted = errors.map((e) => e.abs()).toList()..sort();
      final p90 = absSorted[(absSorted.length * 0.9).floor()];
      expect(mean.abs(), lessThan(0.1), reason: 'bias at $truth: $mean');
      expect(p90, lessThan(0.25),
          reason: '90th percentile error at $truth: $p90');
      expect(unable, lessThan(10), reason: 'unable at $truth: $unable');
    }
  });

  test(
      'the protocol is deterministic for a seed and uses about 20 to 40 symbols',
      () {
    final a = runEye(
        EyeTest(Eye.left,
            set: SymbolSet.hotv, pxPerDeg: ppd, random: Random(7)),
        SimulatedChild(0.3, Random(8)));
    final b = runEye(
        EyeTest(Eye.left,
            set: SymbolSet.hotv, pxPerDeg: ppd, random: Random(7)),
        SimulatedChild(0.3, Random(8)));
    expect(a.toJson(), b.toJson());
    expect(a.trials, inInclusiveRange(15, 45));
    expect(EyeResult.fromJson(a.toJson()).toJson(), a.toJson());
  });
}
