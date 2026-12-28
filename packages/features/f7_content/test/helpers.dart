/// Test doubles for F7: the Kit interfaces, a signing publisher, a fake
/// content service and a scripted downloader.
library;

import 'dart:async';
import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:cryptography/cryptography.dart';
import 'package:f7_content/f7_content.dart';

/// A publisher with a seeded Ed25519 key.
final class Publisher {
  Publisher._(this.keyId, this._pair, this.publicKey);

  /// Creates a publisher from a 32-byte seed.
  static Future<Publisher> create(String keyId, {int seed = 1}) async {
    final pair = await Ed25519().newKeyPairFromSeed(List<int>.filled(32, seed));
    final pub = await pair.extractPublicKey();
    return Publisher._(keyId, pair, pub.bytes);
  }

  final String keyId;
  final SimpleKeyPair _pair;
  final List<int> publicKey;

  /// Signs a catalogue document.
  Future<Map<String, Object?>> sign(Map<String, Object?> unsigned) async {
    final sig = await Ed25519()
        .sign(utf8.encode(canonicalJson(unsigned)), keyPair: _pair);
    return <String, Object?>{...unsigned, 'signature': base64Encode(sig.bytes)};
  }

  /// An unsigned catalogue document.
  Map<String, Object?> document(
          {required String publishedAt,
          required List<Map<String, Object?>> items,
          String catalogId = 'cat_1'}) =>
      <String, Object?>{
        'schemaVersion': 1,
        'catalogId': catalogId,
        'publishedAt': publishedAt,
        'keyId': keyId,
        'items': items,
      };
}

/// An item entry for a document.
Map<String, Object?> entry(String id,
        {String? title,
        int minutes = 10,
        AgeBand band = AgeBand.years3to5,
        List<String> tags = const [],
        String? series,
        String? validFrom,
        String? validUntil,
        DrmScheme drm = DrmScheme.widevine}) =>
    <String, Object?>{
      'id': id,
      'title': title ?? id,
      'durationMs': minutes * 60000,
      'ageBand': band.name,
      'locator': {
        'kind': 'hls',
        'uri': 'https://cdn.example/$id.m3u8',
        'drm': drm.name,
        if (drm != DrmScheme.none) 'licenseUri': 'https://lic.example/$id',
      },
      'tags': tags,
      if (series != null) 'series': series,
      if (validFrom != null) 'validFrom': validFrom,
      if (validUntil != null) 'validUntil': validUntil,
    };

/// A content service that serves whatever it is given.
final class FakeTransport implements CatalogTransport {
  Object? document;
  String? etag;
  bool offline = false;
  int fetches = 0;
  final List<String?> etagsSeen = <String?>[];
  @override
  Future<CatalogFetch?> fetch({String? etag}) async {
    fetches++;
    etagsSeen.add(etag);
    if (offline) throw const SocketLikeException('no network');
    if (etag != null && etag == this.etag) return null;
    return CatalogFetch(document: document, etag: this.etag);
  }
}

/// Stands in for a platform network error.
final class SocketLikeException implements Exception {
  const SocketLikeException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A downloader scripted per item: bytes to report, then success or an
/// error.
final class FakeDownloader implements Downloader {
  final Map<String, int> sizes = <String, int>{};
  final Set<String> failing = <String>{};
  final List<String> deleted = <String>[];
  final Map<String, StreamController<DownloadProgress>> open =
      <String, StreamController<DownloadProgress>>{};

  /// Downloads complete by themselves unless [manual] holds the id.
  final Set<String> manual = <String>{};

  @override
  Stream<DownloadProgress> download(ContentItem item) {
    // ignore: close_sinks, closed by finish() or left to the test isolate
    final c = StreamController<DownloadProgress>();
    open[item.id] = c;
    if (!manual.contains(item.id)) {
      scheduleMicrotask(() => finish(item.id));
    }
    return c.stream;
  }

  /// Completes or fails [id] as scripted.
  void finish(String id) {
    final c = open.remove(id)!;
    final size = sizes[id] ?? 1000;
    c.add(DownloadProgress(bytes: size ~/ 2, totalBytes: size));
    if (failing.contains(id)) {
      c.add(DownloadProgress(
          bytes: size ~/ 2, totalBytes: size, error: 'disk full'));
    } else {
      c.add(
          DownloadProgress(bytes: size, totalBytes: size, path: '/dl/$id.bin'));
    }
    c.close();
  }

  @override
  Future<void> delete(String path) async => deleted.add(path);
}

/// In-memory [FeatureStore].
final class MemoryStore implements FeatureStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> get(String key) async => values[key];
  @override
  Future<void> set(String key, String value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
}

/// Settable [KitClock].
final class FixedClock implements KitClock {
  FixedClock(this.current);
  DateTime current;
  @override
  DateTime now() => current;
  @override
  int monotonicMs() => current.millisecondsSinceEpoch;
  void advance(Duration d) => current = current.add(d);
}

/// Collects log lines.
final class ListLogger implements KitLogger {
  final List<String> lines = <String>[];
  @override
  void info(String message, {Map<String, Object?>? fields}) =>
      lines.add('I $message ${fields ?? ''}');
  @override
  void warn(String message, {Map<String, Object?>? fields}) =>
      lines.add('W $message ${fields ?? ''}');
  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      lines.add('E $message $error');
}

/// Records subscriptions, provided capabilities and content sources.
final class FakeRegistry implements FeatureRegistry {
  final Map<Capability, Object> provided = <Capability, Object>{};
  final List<ContentSource> sources = <ContentSource>[];
  final Map<EventType, List<void Function(KitEvent)>> handlers =
      <EventType, List<void Function(KitEvent)>>{};
  @override
  void on(EventType type, void Function(KitEvent event) handler) =>
      handlers.putIfAbsent(type, () => []).add(handler);
  @override
  StageHandle stage(StageId id) => throw UnsupportedError('no stages');
  @override
  void provide(Capability capability, Object implementation) =>
      provided[capability] = implementation;
  @override
  void provideAttention(Stream<AttentionSampleEvent> samples) =>
      throw UnsupportedError('not declared');
  @override
  void provideDistance(Stream<DistanceSample> samples) =>
      throw UnsupportedError('not declared');
  @override
  void addContentSource(ContentSource source) => sources.add(source);
  @override
  void addDisplayMode(DisplayModeEncoder encoder) =>
      throw UnsupportedError('not declared');

  /// Delivers [event] to every handler of its type.
  void deliver(KitEvent event) {
    for (final h in handlers[event.type] ?? const <void Function(KitEvent)>[]) {
      h(event);
    }
  }
}

/// A delivered Core event.
final class Delivered extends KitEvent implements EventEnvelope {
  Delivered(super.type, this.payload,
      {required this.tsWall,
      this.seq = 1,
      this.sessionId,
      this.source = 'core'});
  @override
  final int seq;
  @override
  final String tsWall;
  @override
  final String? sessionId;
  @override
  final String source;
  @override
  final Map<String, Object?> payload;
  @override
  Map<String, Object?> toJson() => payload;
}

/// Context with fakes.
final class FakeContext implements FeatureContext {
  FakeContext(this.store, this.clock);
  @override
  final MemoryStore store;
  @override
  final FixedClock clock;
  @override
  final ListLogger logger = ListLogger();
  @override
  void publish(KitEvent event) => throw UnsupportedError('not declared');
  @override
  KitScheduler get scheduler => throw UnsupportedError('not declared');
  @override
  KitGeometry get geometry => throw UnsupportedError('no session');
  @override
  LedgerExport get ledgerExport => throw UnsupportedError('not declared');
  @override
  KitSecretStore get secrets => throw UnsupportedError('not declared');
  @override
  T? capability<T>(Capability capability) => null;
}

/// Lets queued microtasks and futures settle.
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
