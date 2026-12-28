/// The content catalogue: merged sources, the local-import default, and
/// the Kernel dropping a disabled feature's items.
library;

import 'dart:async';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';

/// A source with a fixed list.
final class ListSource implements ContentSource {
  ListSource(this.sourceId, this.items);
  @override
  final String sourceId;
  final List<ContentItem> items;
  // ignore: close_sinks, owned by the test and released with the isolate
  final StreamController<void> changed = StreamController<void>.broadcast();
  @override
  Stream<void> get changes => changed.stream;
  @override
  Future<List<ContentItem>> list() async => items;
  @override
  Future<ContentItem?> byId(String id) async =>
      items.where((i) => i.id == id).firstOrNull;
}

/// A source that throws.
final class BrokenSource implements ContentSource {
  @override
  String get sourceId => 'broken';
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<List<ContentItem>> list() => throw StateError('boom');
  @override
  Future<ContentItem?> byId(String id) => throw StateError('boom');
}

ContentItem item(String id, String source, {int minutes = 10}) => ContentItem(
      id: id,
      title: id,
      durationMs: minutes * 60000,
      ageBand: AgeBand.years3to5,
      locator: const ContentLocator(kind: ContentLocatorKind.hls, uri: 'u'),
      sourceId: source,
    );

/// A feature that registers a content source.
final class ContentFeature implements Feature {
  ContentFeature(this.source, {this.declare = true});
  final ContentSource source;
  final bool declare;
  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f_content',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'c',
        description: 'c',
        extensionPoints: declare
            ? {ExtensionPoint.contentProvider}
            : const <ExtensionPoint>{},
        publishes: const {},
        subscribes: const {},
        stages: const {},
        capabilitiesProvided: const {},
        capabilitiesRequired: const {},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: false,
        childFacing: false,
        schemaVersion: 1,
      );
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}
  @override
  void register(FeatureRegistry registry, FeatureContext context) =>
      registry.addContentSource(source);
  @override
  Future<void> dispose() async {}
}

void main() {
  group('ContentCatalog', () {
    test('merges sources in order, skips a faulty one, and forwards changes',
        () async {
      final c = ContentCatalog();
      final a = ListSource('a', [item('a1', 'a'), item('a2', 'a')]);
      final b = ListSource('b', [item('b1', 'b')]);
      var changed = 0;
      c.changes.listen((_) => changed++);
      c
        ..addSource('a', a)
        ..addSource('broken', BrokenSource())
        ..addSource('b', b);
      expect((await c.list()).map((i) => i.id), ['a1', 'a2', 'b1']);
      expect((await c.byId('b1'))!.sourceId, 'b');
      expect(await c.byId('zz'), isNull);
      a.changed.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(changed, 4, reason: 'three adds and one source change');
      c.removeSource('a');
      expect((await c.list()).map((i) => i.id), ['b1']);
      await c.dispose();
    });
  });

  group('LocalContentSource', () {
    test('imports, lists, removes and persists', () async {
      final db = CoreDatabase.open(':memory:', migrations: coreMigrations);
      final s = LocalContentSource(NamespacedStore(db, coreNamespace));
      final imported = await s.import(
          id: 'home_1',
          title: 'Bath time',
          durationMs: 600000,
          ageBand: AgeBand.years3to5,
          path: '/files/bath.mp4');
      expect(imported.locator.kind, ContentLocatorKind.localFile);
      expect(imported.sourceId, 'core');
      await s.import(
          id: 'home_2',
          title: 'Farm',
          durationMs: 1200000,
          ageBand: AgeBand.years5to7,
          path: '/files/farm.mp4');
      expect((await s.list()).map((i) => i.title), ['Bath time', 'Farm']);
      // A second source over the same store sees the same items.
      final again = LocalContentSource(NamespacedStore(db, coreNamespace));
      expect((await again.byId('home_2'))!.durationMinutes, 20);
      expect(await s.remove('home_1'), isTrue);
      expect(await s.remove('home_1'), isFalse);
      expect((await again.list()).map((i) => i.id), ['home_2']);
      expect(
          () => s.import(
              id: '',
              title: 't',
              durationMs: 1,
              ageBand: AgeBand.years3to5,
              path: 'p'),
          throwsArgumentError);
      db.close();
    });
  });

  group('Kernel', () {
    late CoreDatabase db;
    late Ledger ledger;
    late FakeClock clock;

    setUp(() async {
      db = CoreDatabase.open(':memory:', migrations: coreMigrations);
      clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 100000);
      ledger = Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
      await ledger.open();
    });

    tearDown(() => db.close());

    Kernel kernel() => Kernel(
        database: db,
        ledger: ledger,
        clock: clock,
        validator: const PermissiveValidator());

    test('a feature source joins the Core local source and leaves on disable',
        () async {
      final k = kernel();
      final local = LocalContentSource(NamespacedStore(db, coreNamespace));
      await local.import(
          id: 'home_1',
          title: 'Bath time',
          durationMs: 600000,
          ageBand: AgeBand.years3to5,
          path: '/files/bath.mp4');
      k.content.addSource('core', local);
      await k.loadFeatures([
        ContentFeature(ListSource('f_content', [item('lib_1', 'f_content')]))
      ]);
      expect(k.featureById('f_content')!.status, FeatureStatus.enabled);
      expect((await k.content.list()).map((i) => i.id), ['home_1', 'lib_1']);
      k.setKillSwitch('f_content', enabled: false);
      expect((await k.content.list()).map((i) => i.id), ['home_1']);
      expect(k.content.sourceIds, ['core']);
      await k.shutdown();
      expect(repoRoot().existsSync(), isTrue);
    });

    test('an undeclared content source disables the feature', () async {
      final k = kernel();
      await k.loadFeatures([
        ContentFeature(ListSource('f_content', [item('x', 'f_content')]),
            declare: false)
      ]);
      final lf = k.featureById('f_content')!;
      expect(lf.status, FeatureStatus.disabled);
      expect(lf.disableReason, DisableReason.undeclaredExtension);
      expect(await k.content.list(), isEmpty);
      await k.shutdown();
    });
  });
}
