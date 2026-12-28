/// Play history and resume positions.
library;

import 'package:f7_content/f7_content.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('counts plays, keeps the position and resets after finishing', () async {
    final h = PlayHistory(MemoryStore());
    await h.started('a', '2027-01-12T15:00:00Z');
    await h.position('a', 120000, 600000);
    var r = (await h.record('a'))!;
    expect(r.plays, 1);
    expect(r.positionMs, 120000);
    expect(r.finished, isFalse);
    await h.started('a', '2027-01-12T16:00:00Z');
    r = (await h.record('a'))!;
    expect(r.plays, 2);
    expect(r.positionMs, 120000, reason: 'resume where it was left');
    await h.position('a', 560000, 600000);
    expect((await h.record('a'))!.finished, isTrue, reason: 'last minute');
    await h.started('a', '2027-01-13T15:00:00Z');
    expect((await h.record('a'))!.positionMs, 0,
        reason: 'finished: start over');
    await h.started('b', '2027-01-13T16:00:00Z');
    expect((await h.recent()).map((r) => r.itemId), ['b', 'a']);
    await h.position('zz', 5, null);
    expect(await h.record('zz'), isNull,
        reason: 'a tick for an unknown item is ignored');
  });
}
