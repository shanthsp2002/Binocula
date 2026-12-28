/// Downloads: states, budget and eviction.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f7_content/f7_content.dart';
import 'package:test/test.dart';

import 'helpers.dart';

ContentItem item(String id) => ContentItem(
    id: id,
    title: id,
    durationMs: 600000,
    ageBand: AgeBand.years3to5,
    locator: const ContentLocator(kind: ContentLocatorKind.hls, uri: 'u'),
    sourceId: 'f7_content');

void main() {
  late FakeDownloader dl;
  late MemoryStore store;
  late FixedClock clock;
  late DownloadManager m;

  setUp(() {
    dl = FakeDownloader();
    store = MemoryStore();
    clock = FixedClock(DateTime.utc(2027, 1, 12, 15));
    m = DownloadManager(store, dl, maxBytes: 2500, now: () {
      clock.advance(const Duration(seconds: 1));
      return clock.current.toIso8601String();
    });
  });

  tearDown(() => m.dispose());

  test('a download goes downloading, then complete with its path', () async {
    final updates = <DownloadEntry>[];
    m.updates.listen(updates.add);
    dl.sizes['a'] = 1000;
    final e = await m.request(item('a'));
    expect(e.state, DownloadState.downloading);
    await settle();
    final done = (await m.entry('a'))!;
    expect(done.state, DownloadState.complete);
    expect(done.path, '/dl/a.bin');
    expect(done.bytes, 1000);
    expect(await m.isComplete('a'), isTrue);
    expect(await m.usedBytes(), 1000);
    expect(updates.map((u) => u.state), contains(DownloadState.downloading));
    expect(updates.last.state, DownloadState.complete);
    // Asking again does nothing.
    expect((await m.request(item('a'))).state, DownloadState.complete);
    expect(dl.open, isEmpty);
  });

  test('a failure is kept with its reason and can be retried', () async {
    dl.failing.add('a');
    await m.request(item('a'));
    await settle();
    expect((await m.entry('a'))!.state, DownloadState.failed);
    expect((await m.entry('a'))!.error, 'disk full');
    expect(await m.isComplete('a'), isFalse);
    expect(await m.usedBytes(), 0);
    dl.failing.remove('a');
    await m.request(item('a'));
    await settle();
    expect(await m.isComplete('a'), isTrue);
  });

  test('over budget, the least recently played complete download goes first',
      () async {
    dl.sizes['a'] = 1000;
    dl.sizes['b'] = 1000;
    dl.sizes['c'] = 1000;
    await m.request(item('a'));
    await settle();
    await m.request(item('b'));
    await settle();
    await m.touch('a'); // a played after b finished: b is the oldest now.
    await m.request(item('c'));
    await settle();
    expect(await m.isComplete('a'), isTrue);
    expect(await m.isComplete('b'), isFalse, reason: 'evicted');
    expect(await m.isComplete('c'), isTrue, reason: 'the new one is kept');
    expect(dl.deleted, ['/dl/b.bin']);
    expect(await m.usedBytes(), 2000);
    expect((await m.all()).map((e) => e.itemId), ['a', 'c']);
  });

  test('remove cancels an active download or deletes a finished one', () async {
    dl.manual.add('a');
    await m.request(item('a'));
    expect(dl.open.containsKey('a'), isTrue);
    expect(await m.remove('a'), isTrue);
    expect(await m.entry('a'), isNull);
    expect(dl.deleted, isEmpty, reason: 'nothing was written yet');
    await m.request(item('b'));
    await settle();
    expect(await m.remove('b'), isTrue);
    expect(dl.deleted, ['/dl/b.bin']);
    expect(await m.remove('b'), isFalse);
  });
}
