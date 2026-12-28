/// What the child watched: last position for "continue watching", play
/// counts and recency for ranking. Fed by the Core's session events.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// One item's record.
final class PlayRecord {
  /// Creates a record.
  const PlayRecord({
    required this.itemId,
    required this.plays,
    required this.lastPlayedAt,
    required this.positionMs,
    required this.finished,
  });

  /// Parses [toJson].
  factory PlayRecord.fromJson(Map<String, Object?> j) => PlayRecord(
        itemId: j['itemId']! as String,
        plays: j['plays']! as int,
        lastPlayedAt: j['lastPlayedAt']! as String,
        positionMs: j['positionMs']! as int,
        finished: j['finished']! as bool,
      );

  /// Which item.
  final String itemId;

  /// Sessions that played it.
  final int plays;

  /// Last session start (ISO 8601).
  final String lastPlayedAt;

  /// Last playback position.
  final int positionMs;

  /// Within the last minute of the item at the last tick.
  final bool finished;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'itemId': itemId,
        'plays': plays,
        'lastPlayedAt': lastPlayedAt,
        'positionMs': positionMs,
        'finished': finished,
      };
}

/// Play history over the feature store (`play.<id>`, `play.ids`).
final class PlayHistory {
  /// Creates the history.
  const PlayHistory(this.store);

  /// Storage.
  final FeatureStore store;

  /// A session started playing [itemId] at [tsWall].
  Future<void> started(String itemId, String tsWall) async {
    final r = await record(itemId);
    await _write(PlayRecord(
      itemId: itemId,
      plays: (r?.plays ?? 0) + 1,
      lastPlayedAt: tsWall,
      positionMs: r?.finished ?? false ? 0 : r?.positionMs ?? 0,
      finished: false,
    ));
  }

  /// A tick reported [positionMs]; [durationMs] decides `finished`.
  Future<void> position(String itemId, int positionMs, int? durationMs) async {
    final r = await record(itemId);
    if (r == null) return;
    final finished = durationMs != null && positionMs >= durationMs - 60000;
    if (r.positionMs == positionMs && r.finished == finished) return;
    await _write(PlayRecord(
      itemId: itemId,
      plays: r.plays,
      lastPlayedAt: r.lastPlayedAt,
      positionMs: positionMs,
      finished: finished,
    ));
  }

  /// The record for [itemId], or null.
  Future<PlayRecord?> record(String itemId) async {
    final t = await store.get('play.$itemId');
    return t == null
        ? null
        : PlayRecord.fromJson((jsonDecode(t) as Map).cast<String, Object?>());
  }

  /// All records, most recent first.
  Future<List<PlayRecord>> recent() async {
    final out = <PlayRecord>[];
    for (final id in await _ids()) {
      final r = await record(id);
      if (r != null) out.add(r);
    }
    out.sort((a, b) => b.lastPlayedAt.compareTo(a.lastPlayedAt));
    return out;
  }

  Future<void> _write(PlayRecord r) async {
    final ids = await _ids();
    if (!ids.contains(r.itemId)) {
      ids.add(r.itemId);
      await store.set('play.ids', jsonEncode(ids));
    }
    await store.set('play.${r.itemId}', jsonEncode(r.toJson()));
  }

  Future<List<String>> _ids() async {
    final t = await store.get('play.ids');
    return t == null ? <String>[] : (jsonDecode(t) as List).cast<String>();
  }
}
