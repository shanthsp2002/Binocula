/// Downloads for offline play: a budgeted store of completed files with
/// least-recently-played eviction, over a platform [Downloader] that moves
/// the bytes (requirement D8: content must be there when the session is).
library;

import 'dart:async';
import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// Progress of one download.
final class DownloadProgress {
  /// Creates a progress report.
  const DownloadProgress({
    required this.bytes,
    required this.totalBytes,
    this.path,
    this.error,
  });

  /// Bytes so far.
  final int bytes;

  /// Total bytes, or null when unknown.
  final int? totalBytes;

  /// Set on the final report when the file is complete.
  final String? path;

  /// Set on the final report when the download failed.
  final String? error;

  /// True on the last report.
  bool get finished => path != null || error != null;
}

/// Moves bytes for F7. The app implements it over the platform downloader
/// (and the DRM licence fetch where the item is protected).
abstract interface class Downloader {
  /// Downloads [item]; the stream ends after a [DownloadProgress] with
  /// `path` or `error`.
  Stream<DownloadProgress> download(ContentItem item);

  /// Deletes the file at [path]; missing is not an error.
  Future<void> delete(String path);
}

/// Download state.
enum DownloadState {
  /// Waiting or moving bytes.
  downloading,

  /// On the device.
  complete,

  /// Gave up; the entry stays so the parent sees why.
  failed,
}

/// One download.
final class DownloadEntry {
  /// Creates an entry.
  const DownloadEntry({
    required this.itemId,
    required this.state,
    required this.bytes,
    required this.updatedAt,
    this.path,
    this.error,
    this.lastPlayedAt,
  });

  /// Parses [toJson].
  factory DownloadEntry.fromJson(Map<String, Object?> j) => DownloadEntry(
        itemId: j['itemId']! as String,
        state: DownloadState.values.byName(j['state']! as String),
        bytes: j['bytes']! as int,
        updatedAt: j['updatedAt']! as String,
        path: j['path'] as String?,
        error: j['error'] as String?,
        lastPlayedAt: j['lastPlayedAt'] as String?,
      );

  /// Which item.
  final String itemId;

  /// State.
  final DownloadState state;

  /// Bytes on disk (or so far).
  final int bytes;

  /// Last state change (ISO 8601).
  final String updatedAt;

  /// File path when complete.
  final String? path;

  /// Failure reason.
  final String? error;

  /// Last time it was played (ISO 8601), for eviction order.
  final String? lastPlayedAt;

  /// A copy with changes.
  DownloadEntry copyWith({
    DownloadState? state,
    int? bytes,
    String? updatedAt,
    String? path,
    String? error,
    String? lastPlayedAt,
  }) =>
      DownloadEntry(
        itemId: itemId,
        state: state ?? this.state,
        bytes: bytes ?? this.bytes,
        updatedAt: updatedAt ?? this.updatedAt,
        path: path ?? this.path,
        error: error ?? this.error,
        lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      );

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'itemId': itemId,
        'state': state.name,
        'bytes': bytes,
        'updatedAt': updatedAt,
        if (path != null) 'path': path,
        if (error != null) 'error': error,
        if (lastPlayedAt != null) 'lastPlayedAt': lastPlayedAt,
      };
}

/// Downloads over the feature store (`download.<id>`, `download.ids`).
final class DownloadManager {
  /// Creates the manager with a budget of [maxBytes] for completed files.
  DownloadManager(this.store, this.downloader,
      {required this.maxBytes, required this.now});

  /// Storage.
  final FeatureStore store;

  /// Byte mover.
  final Downloader downloader;

  /// Budget for completed downloads.
  final int maxBytes;

  /// Clock (ISO 8601 strings).
  final String Function() now;

  final Map<String, StreamSubscription<DownloadProgress>> _active =
      <String, StreamSubscription<DownloadProgress>>{};
  final StreamController<DownloadEntry> _updates =
      StreamController<DownloadEntry>.broadcast();

  /// Every state change.
  Stream<DownloadEntry> get updates => _updates.stream;

  /// Starts downloading [item]; a complete or active entry is left alone.
  /// Returns the entry.
  Future<DownloadEntry> request(ContentItem item) async {
    final existing = await entry(item.id);
    if (existing != null && existing.state != DownloadState.failed) {
      return existing;
    }
    final e = DownloadEntry(
        itemId: item.id,
        state: DownloadState.downloading,
        bytes: 0,
        updatedAt: now());
    await _write(e);
    _active[item.id] = downloader.download(item).listen(
          (p) => unawaited(_onProgress(item.id, p)),
          onError: (Object err) =>
              unawaited(_finish(item.id, error: err.toString())),
          onDone: () => _active.remove(item.id),
        );
    return e;
  }

  Future<void> _onProgress(String id, DownloadProgress p) async {
    if (p.path != null) {
      await _finish(id, path: p.path, bytes: p.bytes);
    } else if (p.error != null) {
      await _finish(id, error: p.error);
    } else {
      final e = await entry(id);
      if (e != null && e.state == DownloadState.downloading) {
        await _write(e.copyWith(bytes: p.bytes, updatedAt: now()));
      }
    }
  }

  Future<void> _finish(String id,
      {String? path, int? bytes, String? error}) async {
    unawaited(_active.remove(id)?.cancel());
    final e = await entry(id);
    if (e == null) return;
    if (path != null) {
      await _write(e.copyWith(
          state: DownloadState.complete,
          path: path,
          bytes: bytes ?? e.bytes,
          updatedAt: now()));
      await _enforceBudget(keep: id);
    } else {
      await _write(e.copyWith(
          state: DownloadState.failed, error: error, updatedAt: now()));
    }
  }

  /// Cancels an active download or deletes a finished one.
  Future<bool> remove(String id) async {
    unawaited(_active.remove(id)?.cancel());
    final e = await entry(id);
    if (e == null) return false;
    if (e.path != null) await downloader.delete(e.path!);
    final ids = await _ids()
      ..remove(id);
    await store.remove('download.$id');
    await store.set('download.ids', jsonEncode(ids));
    return true;
  }

  /// Notes a play of [id], so it is evicted last.
  Future<void> touch(String id) async {
    final e = await entry(id);
    if (e != null) await _write(e.copyWith(lastPlayedAt: now()));
  }

  /// The entry for [id], or null.
  Future<DownloadEntry?> entry(String id) async {
    final t = await store.get('download.$id');
    return t == null
        ? null
        : DownloadEntry.fromJson(
            (jsonDecode(t) as Map).cast<String, Object?>());
  }

  /// All entries, oldest first.
  Future<List<DownloadEntry>> all() async {
    final out = <DownloadEntry>[];
    for (final id in await _ids()) {
      final e = await entry(id);
      if (e != null) out.add(e);
    }
    return out;
  }

  /// True when [id] is complete on the device.
  Future<bool> isComplete(String id) async =>
      (await entry(id))?.state == DownloadState.complete;

  /// Bytes used by completed downloads.
  Future<int> usedBytes() async {
    var n = 0;
    for (final e in await all()) {
      if (e.state == DownloadState.complete) n += e.bytes;
    }
    return n;
  }

  /// Evicts least-recently-played completed downloads, never [keep], until
  /// the budget holds.
  Future<void> _enforceBudget({required String keep}) async {
    var used = await usedBytes();
    if (used <= maxBytes) return;
    final candidates = (await all())
        .where((e) => e.state == DownloadState.complete && e.itemId != keep)
        .toList()
      ..sort((a, b) => (a.lastPlayedAt ?? a.updatedAt)
          .compareTo(b.lastPlayedAt ?? b.updatedAt));
    for (final e in candidates) {
      if (used <= maxBytes) break;
      await remove(e.itemId);
      used -= e.bytes;
    }
  }

  Future<void> _write(DownloadEntry e) async {
    final ids = await _ids();
    if (!ids.contains(e.itemId)) {
      ids.add(e.itemId);
      await store.set('download.ids', jsonEncode(ids));
    }
    await store.set('download.${e.itemId}', jsonEncode(e.toJson()));
    _updates.add(e);
  }

  Future<List<String>> _ids() async {
    final t = await store.get('download.ids');
    return t == null ? <String>[] : (jsonDecode(t) as List).cast<String>();
  }

  /// Cancels active downloads and closes the stream.
  Future<void> dispose() async {
    for (final s in _active.values) {
      await s.cancel();
    }
    _active.clear();
    await _updates.close();
  }
}
