/// Content types shared by the Core picker and content-providing features
/// (design section 5.11; requirements D2, D8).
///
/// A [ContentSource] offers playable [ContentItem]s; the Core merges every
/// registered source into one catalogue for the picker. Playback itself
/// always goes through the native engine's player, so a source only says
/// *where* an item is ([ContentLocator]) and never touches frames.
library;

/// Age bands for content filtering. Bands overlap at their edges on
/// purpose: a five-year-old may watch 3 to 5 and 5 to 7.
enum AgeBand {
  /// About 3 to 5 years.
  years3to5(3, 5),

  /// About 5 to 7 years.
  years5to7(5, 7),

  /// About 7 to 12 years.
  years7to12(7, 12);

  const AgeBand(this.fromYears, this.toYears);

  /// Lower edge, inclusive.
  final int fromYears;

  /// Upper edge, inclusive.
  final int toYears;

  /// The highest band a child of [ageYears] may watch by default.
  static AgeBand defaultMaxFor(int ageYears) {
    if (ageYears < 5) return AgeBand.years3to5;
    if (ageYears < 7) return AgeBand.years5to7;
    return AgeBand.years7to12;
  }
}

/// How an item is stored or streamed.
enum ContentLocatorKind {
  /// A file on the device (imported or downloaded).
  localFile,

  /// HTTP Live Streaming.
  hls,

  /// MPEG-DASH.
  dash,
}

/// Digital rights management scheme the player must use.
enum DrmScheme {
  /// Unprotected.
  none,

  /// Apple FairPlay (iOS, iPadOS).
  fairplay,

  /// Google Widevine (Android).
  widevine,
}

/// Where an item is and how to unlock it.
final class ContentLocator {
  /// Creates a locator.
  const ContentLocator({
    required this.kind,
    required this.uri,
    this.drm = DrmScheme.none,
    this.licenseUri,
  });

  /// Parses [toJson].
  factory ContentLocator.fromJson(Map<String, Object?> j) => ContentLocator(
        kind: ContentLocatorKind.values.byName(j['kind']! as String),
        uri: j['uri']! as String,
        drm: DrmScheme.values.byName(j['drm'] as String? ?? 'none'),
        licenseUri: j['licenseUri'] as String?,
      );

  /// Storage or stream kind.
  final ContentLocatorKind kind;

  /// File path or stream URL.
  final String uri;

  /// Protection scheme.
  final DrmScheme drm;

  /// License server for [drm], when protected.
  final String? licenseUri;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'kind': kind.name,
        'uri': uri,
        'drm': drm.name,
        if (licenseUri != null) 'licenseUri': licenseUri,
      };
}

/// One playable item.
final class ContentItem {
  /// Creates an item.
  const ContentItem({
    required this.id,
    required this.title,
    required this.durationMs,
    required this.ageBand,
    required this.locator,
    required this.sourceId,
    this.thumbnailUri,
    this.tags = const <String>[],
    this.series,
  });

  /// Parses [toJson].
  factory ContentItem.fromJson(Map<String, Object?> j) => ContentItem(
        id: j['id']! as String,
        title: j['title']! as String,
        durationMs: j['durationMs']! as int,
        ageBand: AgeBand.values.byName(j['ageBand']! as String),
        locator: ContentLocator.fromJson(
            (j['locator']! as Map).cast<String, Object?>()),
        sourceId: j['sourceId']! as String,
        thumbnailUri: j['thumbnailUri'] as String?,
        tags: (j['tags'] as List?)?.cast<String>() ?? const <String>[],
        series: j['series'] as String?,
      );

  /// Stable id (at most 128 characters; it is written into session events).
  final String id;

  /// Title shown to the parent and child.
  final String title;

  /// Running time.
  final int durationMs;

  /// Youngest band it suits.
  final AgeBand ageBand;

  /// Where it is.
  final ContentLocator locator;

  /// The source that offered it (`core` or a feature id).
  final String sourceId;

  /// Picture for the picker.
  final String? thumbnailUri;

  /// Free tags (`animals`, `music`).
  final List<String> tags;

  /// Series or show name, for grouping.
  final String? series;

  /// Running time in whole minutes, rounded up.
  int get durationMinutes => (durationMs + 59999) ~/ 60000;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'title': title,
        'durationMs': durationMs,
        'ageBand': ageBand.name,
        'locator': locator.toJson(),
        'sourceId': sourceId,
        if (thumbnailUri != null) 'thumbnailUri': thumbnailUri,
        'tags': tags,
        if (series != null) 'series': series,
      };
}

/// What the picker asks for.
final class ContentQuery {
  /// Creates a query.
  const ContentQuery({
    this.maxAgeBand,
    this.fitMinutes,
    this.offlineOnly = false,
    this.search,
    this.limit = 50,
  });

  /// Hide items above this band.
  final AgeBand? maxAgeBand;

  /// Prefer items that fit in a block of this many minutes (A3).
  final int? fitMinutes;

  /// Only items playable without a network.
  final bool offlineOnly;

  /// Title, series or tag text.
  final String? search;

  /// At most this many results.
  final int limit;
}

/// A supplier of playable items. Registered with
/// `registry.addContentSource` under the `contentProvider` extension point.
abstract interface class ContentSource {
  /// `core` or the feature id.
  String get sourceId;

  /// Every item offered now.
  Future<List<ContentItem>> list();

  /// One item, or null.
  Future<ContentItem?> byId(String id);

  /// Fires when [list] would change.
  Stream<void> get changes;
}

/// The `contentLibrary` capability: a source that also filters, ranks and
/// knows what is available offline.
abstract interface class ContentLibrary implements ContentSource {
  /// Items for the picker, filtered and ranked.
  Future<List<ContentItem>> pick(ContentQuery query);

  /// True when [id] plays without a network.
  Future<bool> isAvailableOffline(String id);
}
