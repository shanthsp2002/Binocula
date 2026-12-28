/// The feature: refresh, picks, controls, downloads and session events.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f7_content/f7_content.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late Publisher pub;
  late FakeTransport transport;
  late FakeDownloader dl;
  late FakeContext context;
  late FakeRegistry registry;
  late F7ContentFeature f7;

  setUpAll(() async => pub = await Publisher.create('pub-2027'));

  Future<Map<String, Object?>> doc(
          String publishedAt, List<Map<String, Object?>> items) =>
      pub.sign(pub.document(publishedAt: publishedAt, items: items));

  setUp(() async {
    transport = FakeTransport();
    dl = FakeDownloader();
    context =
        FakeContext(MemoryStore(), FixedClock(DateTime.utc(2027, 1, 12, 15)));
    registry = FakeRegistry();
    f7 = F7ContentFeature(
        transport: transport,
        downloader: dl,
        publisherKeys: {pub.keyId: pub.publicKey},
        childAgeYears: 5,
        maxDownloadBytes: 5000);
    f7.register(registry, context);
    transport.document = await doc('2027-01-10T00:00:00Z', [
      entry('ep_1', title: 'Bath time', series: 'Puddle', tags: ['bath']),
      entry('ep_2', title: 'Farm day', minutes: 22, band: AgeBand.years5to7),
      entry('ep_3', title: 'Space race', minutes: 25, band: AgeBand.years7to12),
      entry('ep_4', title: 'Old show', validUntil: '2027-01-01T00:00:00Z'),
      entry('ep_5', title: 'Apple song', minutes: 4, tags: ['music']),
    ]);
    transport.etag = 'v1';
  });

  tearDown(() => f7.dispose());

  test('registers as a source, provides the capability and subscribes', () {
    expect(registry.sources, [f7]);
    expect(registry.provided[Capability.contentLibrary], same(f7));
    expect(
        registry.handlers.keys,
        containsAll([
          EventType.sessionStarted,
          EventType.sessionTick,
          EventType.sessionEnded
        ]));
    expect(f7.sourceId, 'f7_content');
  });

  test('refresh verifies, caches, skips when fresh and honours the etag',
      () async {
    expect(await f7.list(), isEmpty, reason: 'no catalogue yet');
    final r = await f7.refreshCatalog();
    expect(r.outcome, RefreshOutcome.updated);
    expect(r.items, 5);
    expect((await f7.list()).map((i) => i.id), ['ep_1', 'ep_2', 'ep_3', 'ep_5'],
        reason: 'ep_4 licence ended');
    expect((await f7.refreshCatalog()).outcome, RefreshOutcome.unchanged);
    expect(transport.fetches, 1, reason: 'held copy is fresh');
    context.clock.advance(const Duration(hours: 25));
    expect((await f7.refreshCatalog()).outcome, RefreshOutcome.unchanged);
    expect(transport.fetches, 2);
    expect(transport.etagsSeen.last, 'v1',
        reason: 'etag sent back; service said unchanged');
    // Restart: the cached document is restored and still verifies.
    final again = F7ContentFeature(
        transport: transport,
        downloader: dl,
        publisherKeys: {pub.keyId: pub.publicKey},
        childAgeYears: 5);
    again.register(FakeRegistry(), context);
    expect(await again.list(), isEmpty);
    await again.restore();
    expect((await again.list()).length, 4);
    await again.dispose();
  });

  test('a bad, forged or stale catalogue is refused and the held one stands',
      () async {
    await f7.refreshCatalog();
    transport.etag = 'v2';
    transport.document = {
      ...(transport.document! as Map).cast<String, Object?>(),
      'items': <Object?>[]
    };
    var r = await f7.refreshCatalog(force: true);
    expect(r.outcome, RefreshOutcome.refused);
    expect(r.refusal, CatalogRefusal.badSignature);
    expect((await f7.list()).length, 4);
    final other = await Publisher.create('pub-2027', seed: 7);
    transport.document = await other
        .sign(pub.document(publishedAt: '2027-01-11T00:00:00Z', items: []));
    expect((await f7.refreshCatalog(force: true)).refusal,
        CatalogRefusal.badSignature);
    transport.document = await doc('2027-01-09T00:00:00Z', []);
    r = await f7.refreshCatalog(force: true);
    expect(r.refusal, CatalogRefusal.stale);
    expect((await f7.list()).length, 4);
    transport.offline = true;
    expect(
        (await f7.refreshCatalog(force: true)).outcome, RefreshOutcome.offline);
    expect((await f7.list()).length, 4);
    expect(context.logger.lines.where((l) => l.startsWith('W')), hasLength(4));
    // A newer one replaces it.
    transport.offline = false;
    transport.document = await doc('2027-01-11T00:00:00Z', [entry('ep_9')]);
    expect(
        (await f7.refreshCatalog(force: true)).outcome, RefreshOutcome.updated);
    expect((await f7.list()).map((i) => i.id), ['ep_9']);
  });

  test(
      'picks apply the age band, controls, licence, fit and search; favourites first',
      () async {
    await f7.refreshCatalog();
    // Age 5: default band 5 to 7, so Space race (7 to 12) is hidden.
    var picked = await f7.pick(const ContentQuery());
    expect(picked.map((i) => i.id), ['ep_5', 'ep_1', 'ep_2'],
        reason: 'alphabetical by title when unplayed');
    await f7.setFavourite('ep_2', favourite: true);
    picked = await f7.pick(const ContentQuery());
    expect(picked.first.id, 'ep_2');
    await f7.setBlocked('ep_5', blocked: true);
    picked = await f7.pick(const ContentQuery());
    expect(picked.map((i) => i.id), ['ep_2', 'ep_1']);
    expect((await f7.pick(const ContentQuery(fitMinutes: 15))).map((i) => i.id),
        ['ep_1']);
    expect(
        (await f7.pick(const ContentQuery(search: 'puddle'))).map((i) => i.id),
        ['ep_1']);
    expect((await f7.pick(const ContentQuery(search: 'BATH'))).map((i) => i.id),
        ['ep_1']);
    await f7.setControls(
        (await f7.controls()).copyWith(maxAgeBand: AgeBand.years7to12));
    expect((await f7.pick(const ContentQuery())).map((i) => i.id),
        contains('ep_3'));
    expect(
        (await f7.pick(const ContentQuery(maxAgeBand: AgeBand.years3to5)))
            .map((i) => i.id),
        ['ep_1']);
    expect((await f7.pick(const ContentQuery(limit: 1))).length, 1);
    final status = await f7.status();
    expect(status.catalogItems, 5);
    expect(status.licensedItems, 4);
    expect(status.controls.blocked, {'ep_5'});
  });

  test('downloads make items offline and swap the locator to the file',
      () async {
    await f7.refreshCatalog();
    expect(await f7.download('nope'), isNull);
    dl.sizes['ep_1'] = 3000;
    dl.sizes['ep_2'] = 3000;
    expect((await f7.download('ep_1'))!.state, DownloadState.downloading);
    await settle();
    expect(await f7.isAvailableOffline('ep_1'), isTrue);
    final offline = await f7.pick(const ContentQuery(offlineOnly: true));
    expect(offline.map((i) => i.id), ['ep_1']);
    expect(offline.single.locator.kind, ContentLocatorKind.localFile);
    expect(offline.single.locator.uri, '/dl/ep_1.bin');
    expect(offline.single.locator.drm, DrmScheme.widevine,
        reason: 'licence still needed');
    final online =
        (await f7.pick(const ContentQuery())).firstWhere((i) => i.id == 'ep_2');
    expect(online.locator.kind, ContentLocatorKind.hls);
    // Parent's offline-only setting applies to every pick.
    await f7.setControls((await f7.controls()).copyWith(offlineOnly: true));
    expect((await f7.pick(const ContentQuery())).map((i) => i.id), ['ep_1']);
    // Budget 5000: a second 3000-byte file evicts the first.
    await f7.download('ep_2');
    await settle();
    expect(await f7.isAvailableOffline('ep_1'), isFalse);
    expect(await f7.isAvailableOffline('ep_2'), isTrue);
    final status = await f7.status();
    expect(status.downloadsComplete, 1);
    expect(status.downloadBytesUsed, 3000);
    expect(status.downloadBytesBudget, 5000);
  });

  test('session events record plays and positions for continue watching',
      () async {
    await f7.refreshCatalog();
    registry.deliver(Delivered(EventType.sessionStarted, {'contentId': 'ep_2'},
        tsWall: '2027-01-12T15:00:00Z', sessionId: 's1'));
    registry.deliver(Delivered(
        EventType.sessionTick, {'seq': 1, 'playbackPositionMs': 300000},
        tsWall: '2027-01-12T15:05:00Z', sessionId: 's1'));
    registry.deliver(Delivered(
        EventType.sessionEnded, {'endReason': 'parentStop'},
        tsWall: '2027-01-12T15:05:01Z', sessionId: 's1'));
    registry.deliver(Delivered(
        EventType.sessionTick, {'seq': 2, 'playbackPositionMs': 999},
        tsWall: '2027-01-12T15:06:00Z'));
    await settle();
    expect(await f7.resumePositionMs('ep_2'), 300000);
    expect((await f7.history()).single.plays, 1);
    // Unfinished items come before unplayed ones.
    expect((await f7.pick(const ContentQuery())).first.id, 'ep_2');
    registry.deliver(Delivered(EventType.sessionStarted, {'contentId': 'ep_2'},
        tsWall: '2027-01-12T16:00:00Z', sessionId: 's2'));
    registry.deliver(Delivered(
        EventType.sessionTick, {'seq': 1, 'playbackPositionMs': 1300000},
        tsWall: '2027-01-12T16:17:00Z', sessionId: 's2'));
    await settle();
    expect(await f7.resumePositionMs('ep_2'), 0, reason: 'finished');
    // A session on a local item (not ours) is ignored.
    registry.deliver(Delivered(
        EventType.sessionStarted, {'contentId': 'home_1'},
        tsWall: '2027-01-12T17:00:00Z', sessionId: 's3'));
    await settle();
    expect((await f7.history()).map((r) => r.itemId), ['home_1', 'ep_2'],
        reason: 'history is by id; the Core local item counts too');
  });
}
