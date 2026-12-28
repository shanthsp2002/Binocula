/// Drops, baselines and history.
library;

import 'package:f6_acuity/f6_acuity.dart';
import 'package:test/test.dart';

import 'helpers.dart';

EyeResult eye(Eye e, double? logMar) => EyeResult(
    eye: e,
    logMar: logMar,
    trials: 20,
    correct: 15,
    floorLogMar: -0.3,
    floorReached: false,
    unable: logMar == null);

void main() {
  test('drop lines round to whole lines against the baseline', () {
    const base = Baseline(
        logMar: 0.2, source: BaselineSource.clinic, date: '2027-01-01');
    expect(dropLines(eye(Eye.left, 0.4), base), 2);
    expect(dropLines(eye(Eye.left, 0.34), base), 1);
    expect(dropLines(eye(Eye.left, 0.36), base), 2);
    expect(dropLines(eye(Eye.left, 0.1), base), -1);
    expect(dropLines(eye(Eye.left, null), base), isNull);
    expect(dropLines(eye(Eye.left, 0.4), null), isNull);
  });

  test('the book keeps history, baselines and the due date', () async {
    final store = MemoryStore();
    final book = AcuityBook(store);
    expect(await book.isDue('2027-01-12'), isTrue, reason: 'never checked');
    final r = AcuityResult(
        date: '2027-01-12',
        left: eye(Eye.left, 0.3),
        right: eye(Eye.right, 0.0),
        testDistanceCm: 40,
        pxPerDeg: 125,
        set: SymbolSet.lea,
        crowded: true);
    expect(await book.add(r), 0);
    expect(await book.isDue('2027-01-12'), isFalse);
    expect(await book.isDue('2027-02-08'), isFalse, reason: '27 days');
    expect(await book.isDue('2027-02-09'), isTrue, reason: '28 days');
    await book.markDue();
    expect(await book.isDue('2027-01-13'), isTrue);
    expect(await book.add(r), 1);
    expect(await book.isDue('2027-01-13'), isFalse,
        reason: 'a check clears the mark');
    expect((await book.all()).length, 2);
    expect((await book.latest())!.toJson(), r.toJson());
    expect(r.toJson()['monitoringOnly'], isTrue);
    expect(await book.baseline(Eye.left), isNull);
    await book.setBaseline(
        Eye.left,
        const Baseline(
            logMar: 0.2, source: BaselineSource.clinic, date: '2027-01-01'));
    expect((await book.baseline(Eye.left))!.source, BaselineSource.clinic);
  });
}
