/// Feature F7, Content Library: licensed and curated children's video for
/// the picker, with age filters, parental selection, downloads for offline
/// play and "continue watching" (design section 6, F7; requirements D2,
/// D8).
///
/// What it does:
/// - Fetches a signed catalogue from the content service, verifies it
///   against pinned publisher keys, caches it, and refuses anything that
///   does not verify, keeping the last good one.
/// - Registers itself as a content source, so the Core picker shows its
///   items beside the parent's own imported files, and provides the
///   `contentLibrary` capability for filtered, ranked picks.
/// - Applies parental controls (age band, hidden items, "their shows",
///   offline only), licence windows and the planned block length (A3).
/// - Downloads items for offline play under a byte budget, evicting the
///   least recently played first.
/// - Follows the Core's session events to remember where each item was
///   left, for resume and ranking.
///
/// What it does not do: play anything (the native engine's player does,
/// DRM included), or touch dose, prescription or therapy state.
library;

import 'dart:async';
import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

import 'src/catalog.dart';
import 'src/controls.dart';
import 'src/downloads.dart';
import 'src/history.dart';

export 'src/catalog.dart';
export 'src/controls.dart';
export 'src/downloads.dart';
export 'src/history.dart';

/// Storage schema version: 1 = key-value records `catalog.*`, `controls`,
/// `download.*`, `play.*`.
const int f7SchemaVersion = 1;

/// Default budget for downloads (2 GiB).
const int defaultMaxDownloadBytes = 2 * 1024 * 1024 * 1024;

/// Refresh the catalogue when the held copy is older than this.
const Duration catalogMaxAge = Duration(hours: 24);

/// What a refresh did.
enum RefreshOutcome {
  /// A newer catalogue was verified and stored.
  updated,

  /// The service said nothing changed, or the held copy is current.
  unchanged,

  /// The fetch failed (offline, server error); the held copy stands.
  offline,

  /// The document was refused; the held copy stands.
  refused,
}

/// The result of [F7ContentFeature.refreshCatalog].
final class RefreshResult {
  /// Creates a result.
  const RefreshResult(this.outcome, {this.refusal, this.items});

  /// What happened.
  final RefreshOutcome outcome;

  /// Why it was refused, when it was.
  final CatalogRefusal? refusal;

  /// Items in the catalogue now held, when updated.
  final int? items;
}

/// What Parent Settings shows.
final class LibraryStatus {
  /// Creates a status.
  const LibraryStatus({
    required this.catalogItems,
    required this.licensedItems,
    required this.catalogPublishedAt,
    required this.controls,
    required this.downloadsComplete,
    required this.downloadBytesUsed,
    required this.downloadBytesBudget,
  });

  /// Items in the held catalogue.
  final int catalogItems;

  /// Of those, licensed today.
  final int licensedItems;

  /// When the held catalogue was published, or null for none.
  final String? catalogPublishedAt;

  /// The controls in force.
  final ParentalControls controls;

  /// Downloads on the device.
  final int downloadsComplete;

  /// Bytes they use.
  final int downloadBytesUsed;

  /// The budget.
  final int downloadBytesBudget;
}

/// The feature.
final class F7ContentFeature implements Feature, ContentLibrary {
  /// Creates the feature. [publisherKeys] are the pinned Ed25519 public
  /// keys by key id; [childAgeYears] sets the default age band.
  F7ContentFeature({
    required CatalogTransport transport,
    required Downloader downloader,
    required Map<String, List<int>> publisherKeys,
    required this.childAgeYears,
    this.maxDownloadBytes = defaultMaxDownloadBytes,
  })  : _transport = transport,
        _downloader = downloader,
        _verifier = CatalogVerifier(publisherKeys);

  final CatalogTransport _transport;
  final Downloader _downloader;
  final CatalogVerifier _verifier;

  /// Child's age, for the default band.
  final int childAgeYears;

  /// Download budget.
  final int maxDownloadBytes;

  FeatureContext? _context;
  Catalog? _catalog;
  DownloadManager? _downloads;
  PlayHistory? _history;
  String? _playingId;
  Future<void> _historyQueue = Future<void>.value();
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: f7SourceId,
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Content Library',
        description:
            "Licensed and curated children's video with age filters, downloads for offline play and parental selection.",
        extensionPoints: {
          ExtensionPoint.contentProvider,
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.eventSubscribe,
        },
        publishes: const <EventType>{},
        subscribes: {
          EventType.sessionStarted,
          EventType.sessionTick,
          EventType.sessionEnded,
        },
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.contentLibrary},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: true,
        declaresCamera: false,
        storesPersonalData: true,
        childFacing: false,
        schemaVersion: f7SchemaVersion,
      );

  /// Version 1 is key-value only; nothing to create.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _context = context;
    _downloads = DownloadManager(context.store, _downloader,
        maxBytes: maxDownloadBytes, now: _now);
    _history = PlayHistory(context.store);
    registry
      ..addContentSource(this)
      ..provide(Capability.contentLibrary, this)
      ..on(EventType.sessionStarted, _onSessionStarted)
      ..on(EventType.sessionTick, _onSessionTick)
      ..on(EventType.sessionEnded, (_) => _playingId = null);
  }

  /// Loads the cached catalogue. The app calls it once after the Kernel
  /// has loaded features; [pick] works without it on the local items.
  Future<void> restore() async {
    final t = await _context!.store.get('catalog.document');
    if (t == null) return;
    final (c, _) = await _verifier.verify(jsonDecode(t));
    _catalog = c;
    if (c == null) {
      // A cached document that no longer verifies (key rotated, store
      // damaged) is dropped rather than trusted.
      await _context!.store.remove('catalog.document');
    }
  }

  /// Fetches the catalogue if the held copy is missing or older than
  /// [catalogMaxAge], or always when [force]. Never throws.
  Future<RefreshResult> refreshCatalog({bool force = false}) async {
    final store = _context!.store;
    final fetchedAt = await store.get('catalog.fetchedAt');
    if (!force && _catalog != null && fetchedAt != null) {
      final age = _context!.clock.now().difference(DateTime.parse(fetchedAt));
      if (age < catalogMaxAge) {
        return const RefreshResult(RefreshOutcome.unchanged);
      }
    }
    final CatalogFetch? fetched;
    try {
      fetched = await _transport.fetch(etag: await store.get('catalog.etag'));
    } on Object catch (e) {
      _context!.logger.warn('catalog fetch failed',
          fields: <String, Object?>{'error': e.toString()});
      return const RefreshResult(RefreshOutcome.offline);
    }
    if (fetched == null) {
      await store.set('catalog.fetchedAt', _now());
      return const RefreshResult(RefreshOutcome.unchanged);
    }
    final (c, refusal) = await _verifier.verify(fetched.document);
    if (c == null) {
      _context!.logger.warn('catalog refused',
          fields: <String, Object?>{'reason': refusal!.name});
      return RefreshResult(RefreshOutcome.refused, refusal: refusal);
    }
    if (_catalog != null &&
        c.publishedAt.compareTo(_catalog!.publishedAt) <= 0) {
      await store.set('catalog.fetchedAt', _now());
      _context!.logger.warn('catalog refused',
          fields: <String, Object?>{'reason': CatalogRefusal.stale.name});
      return const RefreshResult(RefreshOutcome.refused,
          refusal: CatalogRefusal.stale);
    }
    await store.set('catalog.document', jsonEncode(fetched.document));
    await store.set('catalog.fetchedAt', _now());
    if (fetched.etag != null) await store.set('catalog.etag', fetched.etag!);
    _catalog = c;
    _changes.add(null);
    _context!.logger.info('catalog updated', fields: <String, Object?>{
      'catalogId': c.catalogId,
      'publishedAt': c.publishedAt,
      'items': c.items.length,
    });
    return RefreshResult(RefreshOutcome.updated, items: c.items.length);
  }

  // ContentSource.

  @override
  String get sourceId => f7SourceId;

  @override
  Stream<void> get changes => _changes.stream;

  /// Licensed items, before parental controls (the Core picker applies
  /// [pick] through the capability; this is the raw source view).
  @override
  Future<List<ContentItem>> list() async =>
      _catalog?.licensedAt(_context!.clock.now()) ?? const <ContentItem>[];

  @override
  Future<ContentItem?> byId(String id) async {
    final li = _catalog?.byId(id);
    if (li == null || !li.licensedAt(_context!.clock.now())) return null;
    return li.item;
  }

  // ContentLibrary.

  /// Items for the picker: allowed by the controls, licensed, offline when
  /// asked, fitting the block when asked; ordered "their shows", then
  /// unfinished (continue watching), then recently played, then the rest.
  /// A downloaded item plays with the local file.
  @override
  Future<List<ContentItem>> pick(ContentQuery query) async {
    final controls = await this.controls();
    final maxBand = query.maxAgeBand ?? controls.maxAgeBand;
    final offlineOnly = query.offlineOnly || controls.offlineOnly;
    final search = query.search?.trim().toLowerCase();
    final out = <ContentItem>[];
    for (final item in await list()) {
      if (!controls.allows(item) || item.ageBand.index > maxBand.index) {
        continue;
      }
      if (query.fitMinutes != null &&
          item.durationMinutes > query.fitMinutes!) {
        continue;
      }
      if (search != null && search.isNotEmpty && !_matches(item, search)) {
        continue;
      }
      final entry = await _downloads!.entry(item.id);
      final offline = entry?.state == DownloadState.complete;
      if (offlineOnly && !offline) continue;
      out.add(offline ? _asLocal(item, entry!.path!) : item);
    }
    final rank = <String, int>{};
    final recent = await _history!.recent();
    for (var i = 0; i < recent.length; i++) {
      rank[recent[i].itemId] = recent[i].finished ? 1000 + i : i;
    }
    int score(ContentItem i) {
      if (controls.favourites.contains(i.id)) return -1000000;
      return rank[i.id] ?? 1000000;
    }

    out.sort((a, b) {
      final c = score(a).compareTo(score(b));
      return c != 0 ? c : a.title.compareTo(b.title);
    });
    return out.take(query.limit).toList();
  }

  @override
  Future<bool> isAvailableOffline(String id) => _downloads!.isComplete(id);

  // Parental controls (behind the Core's parent gate).

  /// The controls in force (defaults from the child's age).
  Future<ParentalControls> controls() async {
    final t = await _context!.store.get('controls');
    final fallback = AgeBand.defaultMaxFor(childAgeYears);
    return t == null
        ? ParentalControls(maxAgeBand: fallback)
        : ParentalControls.fromJson(
            (jsonDecode(t) as Map).cast<String, Object?>(),
            fallback: fallback);
  }

  /// Replaces the controls.
  Future<void> setControls(ParentalControls c) async {
    await _context!.store.set('controls', jsonEncode(c.toJson()));
    _changes.add(null);
  }

  /// Hides or shows [itemId].
  Future<void> setBlocked(String itemId, {required bool blocked}) async {
    final c = await controls();
    final set = Set<String>.of(c.blocked);
    blocked ? set.add(itemId) : set.remove(itemId);
    await setControls(c.copyWith(blocked: set));
  }

  /// Adds or removes [itemId] from "their shows".
  Future<void> setFavourite(String itemId, {required bool favourite}) async {
    final c = await controls();
    final set = Set<String>.of(c.favourites);
    favourite ? set.add(itemId) : set.remove(itemId);
    await setControls(c.copyWith(favourites: set));
  }

  // Downloads.

  /// Downloads.
  DownloadManager get downloads => _downloads!;

  /// Starts a download of [itemId]; null when it is not in the catalogue.
  Future<DownloadEntry?> download(String itemId) async {
    final item = await byId(itemId);
    return item == null ? null : _downloads!.request(item);
  }

  // History.

  /// The position to resume [itemId] from, 0 for the start.
  Future<int> resumePositionMs(String itemId) async {
    final r = await _history!.record(itemId);
    return r == null || r.finished ? 0 : r.positionMs;
  }

  /// Play history, most recent first.
  Future<List<PlayRecord>> history() => _history!.recent();

  /// The settings view.
  Future<LibraryStatus> status() async {
    final c = await controls();
    final all = await _downloads!.all();
    return LibraryStatus(
      catalogItems: _catalog?.items.length ?? 0,
      licensedItems: (await list()).length,
      catalogPublishedAt: _catalog?.publishedAt,
      controls: c,
      downloadsComplete:
          all.where((e) => e.state == DownloadState.complete).length,
      downloadBytesUsed: await _downloads!.usedBytes(),
      downloadBytesBudget: maxDownloadBytes,
    );
  }

  void _onSessionStarted(KitEvent e) {
    if (e is! EventEnvelope) return;
    final id = (e as EventEnvelope).payload['contentId'] as String?;
    _playingId = id;
    if (id == null) return;
    final tsWall = (e as EventEnvelope).tsWall;
    _enqueue(() => _history!.started(id, tsWall));
    _enqueue(() => _downloads!.touch(id));
  }

  void _onSessionTick(KitEvent e) {
    final id = _playingId;
    if (id == null || e is! EventEnvelope) return;
    final pos = (e as EventEnvelope).payload['playbackPositionMs'] as int?;
    if (pos == null) return;
    _enqueue(() async {
      final item = await byId(id);
      await _history!.position(id, pos, item?.durationMs);
    });
  }

  /// History writes run one after another, in event order, so a tick can
  /// never overtake the start that creates its record.
  void _enqueue(Future<void> Function() op) {
    _historyQueue = _historyQueue.then((_) => op()).catchError((Object e) {
      _context!.logger.warn('history write failed',
          fields: <String, Object?>{'error': e.toString()});
    });
  }

  bool _matches(ContentItem i, String q) =>
      i.title.toLowerCase().contains(q) ||
      (i.series?.toLowerCase().contains(q) ?? false) ||
      i.tags.any((t) => t.toLowerCase().contains(q));

  ContentItem _asLocal(ContentItem i, String path) => ContentItem(
        id: i.id,
        title: i.title,
        durationMs: i.durationMs,
        ageBand: i.ageBand,
        locator: ContentLocator(
            kind: ContentLocatorKind.localFile,
            uri: path,
            drm: i.locator.drm,
            licenseUri: i.locator.licenseUri),
        sourceId: i.sourceId,
        thumbnailUri: i.thumbnailUri,
        tags: i.tags,
        series: i.series,
      );

  String _now() => _context!.clock.now().toUtc().toIso8601String();

  @override
  Future<void> dispose() async {
    await _downloads?.dispose();
    await _changes.close();
  }
}
