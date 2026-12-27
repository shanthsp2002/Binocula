/// The sticker book: every sticker the child has earned, kept in the
/// feature's store, and the gentle counts shown on Home. Nothing here can
/// go down; there is no "streak lost" state (no loss-aversion mechanics).
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

import 'stickers.dart';

/// Counts for the Home card.
final class BookSummary {
  /// Creates a summary.
  const BookSummary(
      {required this.total,
      required this.distinct,
      required this.daysThisWeek,
      required this.runDays,
      required this.byTheme});

  /// Stickers earned in all.
  final int total;

  /// Distinct stickers collected (out of the catalogue).
  final int distinct;

  /// Days in the last 7 with at least one sticker.
  final int daysThisWeek;

  /// Consecutive days ending today or yesterday with a sticker. Shown as
  /// "suns in a row", never as something that can break.
  final int runDays;

  /// Count per theme.
  final Map<String, int> byTheme;
}

/// Storage: `grants:<childId>` holds the JSON list of grants, oldest first.
final class StickerBook {
  /// Creates a book over the feature store.
  const StickerBook(this.store);

  /// Feature storage.
  final FeatureStore store;

  static String _key(String childId) => 'grants:$childId';

  /// All grants for [childId], oldest first.
  Future<List<StickerGrant>> grants(String childId) async {
    final raw = await store.get(_key(childId));
    if (raw == null) return <StickerGrant>[];
    return (jsonDecode(raw) as List<Object?>)
        .cast<Map<String, Object?>>()
        .map(StickerGrant.fromJson)
        .toList();
  }

  /// Appends [grant].
  Future<void> add(String childId, StickerGrant grant) async {
    final all = await grants(childId)
      ..add(grant);
    await store.set(
        _key(childId), jsonEncode(all.map((g) => g.toJson()).toList()));
  }

  /// Ids collected so far.
  Future<Set<String>> collected(String childId) async =>
      (await grants(childId)).map((g) => g.stickerId).toSet();

  /// True if a showed-up sticker was granted on [date].
  Future<bool> hadShowedUp(String childId, String date) async =>
      (await grants(childId))
          .any((g) => g.date == date && g.reason == GrantReason.showedUp);

  /// Counts for [today].
  Future<BookSummary> summary(String childId, String today) async {
    final all = await grants(childId);
    final days = all.map((g) => g.date).toSet();
    final t = DateTime.parse(today);
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    var week = 0;
    for (var i = 0; i < 7; i++) {
      if (days.contains(fmt(t.subtract(Duration(days: i))))) week++;
    }
    var run = 0;
    var cursor = days.contains(today) ? t : t.subtract(const Duration(days: 1));
    while (days.contains(fmt(cursor))) {
      run++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    final byTheme = <String, int>{};
    for (final g in all) {
      final theme = stickerById(g.stickerId)?.theme ?? 'other';
      byTheme[theme] = (byTheme[theme] ?? 0) + 1;
    }
    return BookSummary(
        total: all.length,
        distinct: all.map((g) => g.stickerId).toSet().length,
        daysThisWeek: week,
        runDays: run,
        byTheme: byTheme);
  }
}
