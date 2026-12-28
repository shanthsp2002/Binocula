/// The content catalogue: every registered [ContentSource] merged for the
/// picker, plus the Core's own local-import source (design section 5.11).
///
/// Sources are keyed by the feature that registered them, so the Kernel
/// can drop a disabled feature's items at once. The Core default,
/// [LocalContentSource], holds files the parent imported through the
/// system picker and keeps Phase 1 playable without any library.
library;

import 'dart:async';
import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

import '../store/settings_store.dart';

/// All sources, merged.
final class ContentCatalog {
  final Map<String, ContentSource> _sources = <String, ContentSource>{};
  final Map<String, StreamSubscription<void>> _subs =
      <String, StreamSubscription<void>>{};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Source ids registered now.
  Iterable<String> get sourceIds => _sources.keys;

  /// Fires when any source changes or the set of sources changes.
  Stream<void> get changes => _changes.stream;

  /// Adds [source] under [ownerId], replacing an earlier one by that owner.
  void addSource(String ownerId, ContentSource source) {
    removeSource(ownerId);
    _sources[ownerId] = source;
    _subs[ownerId] = source.changes.listen((_) => _changes.add(null));
    _changes.add(null);
  }

  /// Drops the source [ownerId] registered, if any.
  void removeSource(String ownerId) {
    final had = _sources.remove(ownerId) != null;
    unawaited(_subs.remove(ownerId)?.cancel());
    if (had) _changes.add(null);
  }

  /// Every item from every source, in registration order. A source that
  /// throws contributes nothing rather than failing the picker.
  Future<List<ContentItem>> list() async {
    final out = <ContentItem>[];
    for (final s in _sources.values) {
      try {
        out.addAll(await s.list());
      } on Object {
        // A faulty source must not empty the picker; the feature's own
        // watchdog and log cover the fault.
      }
    }
    return out;
  }

  /// The first source's item with [id], or null.
  Future<ContentItem?> byId(String id) async {
    for (final s in _sources.values) {
      try {
        final item = await s.byId(id);
        if (item != null) return item;
      } on Object {
        // See [list].
      }
    }
    return null;
  }

  /// Releases subscriptions.
  Future<void> dispose() async {
    for (final s in _subs.values) {
      await s.cancel();
    }
    _subs.clear();
    await _changes.close();
  }
}

/// The Core default `contentLibrary`: files imported from the device.
/// Items live in the Core namespace under `content.<id>` with the id list
/// at `content.ids`.
final class LocalContentSource implements ContentSource {
  /// Creates the source over the Core's [store].
  LocalContentSource(this.store);

  /// Storage.
  final NamespacedStore store;

  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  String get sourceId => 'core';

  @override
  Stream<void> get changes => _changes.stream;

  /// Records a file the parent imported. [id] must be unique and at most
  /// 128 characters; [path] is the device path the player opens.
  Future<ContentItem> import({
    required String id,
    required String title,
    required int durationMs,
    required AgeBand ageBand,
    required String path,
  }) async {
    if (id.isEmpty || id.length > 128) {
      throw ArgumentError.value(id, 'id', 'must be 1 to 128 characters');
    }
    final item = ContentItem(
      id: id,
      title: title,
      durationMs: durationMs,
      ageBand: ageBand,
      locator: ContentLocator(kind: ContentLocatorKind.localFile, uri: path),
      sourceId: sourceId,
    );
    final ids = await _ids();
    if (!ids.contains(id)) ids.add(id);
    await store.set('content.$id', jsonEncode(item.toJson()));
    await store.set('content.ids', jsonEncode(ids));
    _changes.add(null);
    return item;
  }

  /// Forgets an imported file (the file itself is the app's to delete).
  Future<bool> remove(String id) async {
    final ids = await _ids();
    if (!ids.remove(id)) return false;
    await store.remove('content.$id');
    await store.set('content.ids', jsonEncode(ids));
    _changes.add(null);
    return true;
  }

  @override
  Future<List<ContentItem>> list() async {
    final out = <ContentItem>[];
    for (final id in await _ids()) {
      final item = await byId(id);
      if (item != null) out.add(item);
    }
    return out;
  }

  @override
  Future<ContentItem?> byId(String id) async {
    final t = await store.get('content.$id');
    return t == null
        ? null
        : ContentItem.fromJson((jsonDecode(t) as Map).cast<String, Object?>());
  }

  Future<List<String>> _ids() async {
    final t = await store.get('content.ids');
    return t == null ? <String>[] : (jsonDecode(t) as List).cast<String>();
  }
}
