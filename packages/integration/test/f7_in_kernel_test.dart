/// F7 Content Library inside the Core Kernel beside the Core's own
/// local-import source.
///
/// Proves: the Core catalogue lists the parent's imported files and the
/// licensed items together, and the `contentLibrary` capability resolves
/// to F7; a session the Core runs on an F7 item is ledgered with that
/// content id and F7 learns the resume position from the Core's own
/// session ticks; the kill switch removes F7's items from the catalogue at
/// once while the local files stay; every event is schema-valid.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:cryptography/cryptography.dart';
import 'package:f7_content/f7_content.dart';
import 'package:test/test.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';

Directory repoRoot() {
  var dir = Directory.current;
  while (!Directory('${dir.path}/Specs').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repository root not found');
    dir = parent;
  }
  return dir;
}

Map<String, Object?> readJson(String relative) =>
    jsonDecode(File('${repoRoot().path}/$relative').readAsStringSync())
        as Map<String, Object?>;

final class FakeDriver implements RenderDriver {
  int next = 1;
  @override
  Future<int> uploadMask(Uint8List rg8,
          {required int widthPx, required int heightPx}) async =>
      next++;
  @override
  void setParams(Map<String, Object?> paramsJson) {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
}

/// Serves one signed document.
final class FixedTransport implements CatalogTransport {
  FixedTransport(this.document);
  final Map<String, Object?> document;
  @override
  Future<CatalogFetch?> fetch({String? etag}) async =>
      CatalogFetch(document: document, etag: 'v1');
}

/// Never asked to move bytes here.
final class NoDownloader implements Downloader {
  @override
  Stream<DownloadProgress> download(ContentItem item) => const Stream.empty();
  @override
  Future<void> delete(String path) async {}
}

void main() {
  late SpecSchemaValidator validator;
  late CoreDatabase db;
  late FakeClock clock;
  late Ledger ledger;
  late ChildProfile child;
  late Prescription rx;
  late TherapyGeometry geometryConst;
  late DeviceGeometry device;
  late Map<String, Object?> signedCatalog;
  late List<int> publisherKey;
  var ids = 0;
  String newId() =>
      '7a2d1d3e-0000-4000-8000-0000000${(++ids).toString().padLeft(5, '0')}';

  setUpAll(() async {
    final dir = Directory('${repoRoot().path}/Specs/schemas');
    validator = SpecSchemaValidator({
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('.schema.json'))
          f.uri.pathSegments.last:
              readJson('Specs/schemas/${f.uri.pathSegments.last}'),
    });
    geometryConst = TherapyGeometry.fromJson(
        readJson('Specs/devices/therapy_geometry.json'));
    final profiles = DisplayProfiles.fromJson(
        readJson('Specs/devices/display_profiles.json'));
    device = DeviceGeometry.fromProfile(profiles.byId('iphone_12')!,
        deviceId: 'dev_1',
        geometryVersion: geometryConst.version,
        updatedAt: '2027-01-12T16:00:00.000Z');
    final pair = await Ed25519().newKeyPairFromSeed(List<int>.filled(32, 3));
    publisherKey = (await pair.extractPublicKey()).bytes;
    final unsigned = <String, Object?>{
      'schemaVersion': 1,
      'catalogId': 'cat_1',
      'publishedAt': '2027-01-10T00:00:00Z',
      'keyId': 'pub-2027',
      'items': [
        {
          'id': 'lib_puddle_01',
          'title': 'Puddle: Bath time',
          'durationMs': 11 * 60000,
          'ageBand': 'years3to5',
          'locator': {
            'kind': 'hls',
            'uri': 'https://cdn.example/puddle01.m3u8',
            'drm': 'fairplay',
            'licenseUri': 'https://lic.example/puddle01'
          },
          'tags': ['bath'],
          'series': 'Puddle'
        },
        {
          'id': 'lib_space_07',
          'title': 'Space race',
          'durationMs': 25 * 60000,
          'ageBand': 'years7to12',
          'locator': {'kind': 'dash', 'uri': 'https://cdn.example/space07.mpd'},
          'tags': <String>[]
        },
      ],
    };
    final sig = await Ed25519()
        .sign(utf8.encode(canonicalJson(unsigned)), keyPair: pair);
    signedCatalog = {...unsigned, 'signature': base64Encode(sig.bytes)};
  });

  setUp(() async {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 100000);
    ledger = Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
    await ledger.open();
    child = ChildProfile.fromJson(
        readJson('Specs/schemas/examples/valid/child_profile/basic.json'));
    ChildProfileStore(db).save(child);
    rx = Prescription.fromJson(
        readJson('Specs/schemas/examples/valid/prescription/local_ramp.json'));
  });

  tearDown(() => db.close());

  test(
      'local imports and the licensed library share one catalogue; a session on a library item feeds resume; the kill switch drops it',
      () async {
    final k = Kernel(
        database: db, ledger: ledger, clock: clock, validator: validator);
    final local = LocalContentSource(NamespacedStore(db, coreNamespace));
    await local.import(
        id: 'home_1',
        title: 'Grandma video',
        durationMs: 5 * 60000,
        ageBand: AgeBand.years3to5,
        path: '/files/grandma.mp4');
    k.content.addSource('core', local);
    final f7 = F7ContentFeature(
        transport: FixedTransport(signedCatalog),
        downloader: NoDownloader(),
        publisherKeys: {'pub-2027': publisherKey},
        childAgeYears: 5);
    await k.loadFeatures([f7]);
    expect(k.featureById('f7_content')!.status, FeatureStatus.enabled);
    expect(k.capabilities.providerOf(Capability.contentLibrary)!.ownerId,
        'f7_content');
    expect((await f7.refreshCatalog()).outcome, RefreshOutcome.updated);

    // The Core catalogue: imported file first, then the licensed items.
    expect((await k.content.list()).map((i) => i.id),
        ['home_1', 'lib_puddle_01', 'lib_space_07']);
    expect((await k.content.byId('lib_puddle_01'))!.locator.drm,
        DrmScheme.fairplay);
    // The picker through the capability: age 5 hides the 7-to-12 item.
    final library =
        k.capabilities.resolve<ContentLibrary>(Capability.contentLibrary)!;
    expect((await library.pick(const ContentQuery())).map((i) => i.id),
        ['lib_puddle_01']);
    expect((await library.pick(const ContentQuery(fitMinutes: 10))), isEmpty);

    // A session on the library item, run by the Core engine.
    final engine = SessionEngine(
      config: SessionConfig(
        sessionId: newId(),
        childId: child.id,
        prescription: rx,
        contrastState: const ContrastState(
            date: '2027-01-12',
            fellowContrastPercent: 20,
            previousPercent: null,
            policyType: 'ramp',
            reason: ContrastReason.initial,
            qualifyingMinutesObserved: null),
        geometry: GeometryService(geometryConst, device),
        plannedMinutes: 15,
        amblyopicEye: child.amblyopicEye,
        leftFilter: 'red',
        rightFilter: 'cyan',
        viewportWidthPx: 64,
        viewportHeightPx: 36,
        targetFps: 60,
        deviceId: 'dev_1',
        appVersion: coreVersion,
        contentId: 'lib_puddle_01',
      ),
      driver: FakeDriver(),
      clock: clock,
      sink: k,
    );
    await engine.start();
    var position = 0;
    for (var i = 0; i < 180; i++) {
      clock.advance(const Duration(seconds: 1));
      position += 1000;
      await engine.tick(EngineStatsSample(playbackPositionMs: position));
    }
    await engine.end(EndReason.parentStopped);
    await k.bus.drain();
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(await f7.resumePositionMs('lib_puddle_01'), 180000);
    expect((await f7.history()).single.plays, 1);

    await ledger.flush();
    final events = ledger.allEvents();
    final started =
        events.where((e) => e.type == EventType.sessionStarted).single;
    expect(started.payload['contentId'], 'lib_puddle_01');
    for (final e in events) {
      expect(validator.validateEvent(e.type, e.payload), isEmpty);
    }
    expect(ledger.verify().integrity, LedgerIntegrity.ok);

    // Kill switch: the library leaves the catalogue; the parent's file stays.
    k.setKillSwitch('f7_content', enabled: false);
    expect((await k.content.list()).map((i) => i.id), ['home_1']);
    expect(k.capabilities.providerOf(Capability.contentLibrary), isNull);
    await k.shutdown();
  });

  test('an unverifiable catalogue leaves only the local files', () async {
    final k = Kernel(
        database: db, ledger: ledger, clock: clock, validator: validator);
    k.content.addSource(
        'core', LocalContentSource(NamespacedStore(db, coreNamespace)));
    final f7 = F7ContentFeature(
        transport: FixedTransport({
          ...signedCatalog,
          'signature': base64Encode(List<int>.filled(64, 1))
        }),
        downloader: NoDownloader(),
        publisherKeys: {'pub-2027': publisherKey},
        childAgeYears: 5);
    await k.loadFeatures([f7]);
    final r = await f7.refreshCatalog();
    expect(r.outcome, RefreshOutcome.refused);
    expect(r.refusal, CatalogRefusal.badSignature);
    expect(await k.content.list(), isEmpty);
    expect(k.featureById('f7_content')!.status, FeatureStatus.enabled,
        reason: 'a bad catalogue is a refused document, not a feature fault');
    await k.shutdown();
  });
}
