/// The content picker's logic (design 8, principle 6: the picker comes
/// right after Play): which items fit the planned block and the child's
/// age, in what order, and how an item becomes something the engine loads.
library;

import 'package:binocula_kit/binocula_kit.dart';

import '../ports.dart';

/// One pickable item with how well it fits.
final class ContentChoice {
  /// Creates a choice.
  const ContentChoice(
      {required this.item, required this.fitsBlock, required this.minutes});

  /// The catalogue item.
  final ContentItem item;

  /// Whether it is no longer than the planned block (shorter items are
  /// fine: the block continues with the next pick).
  final bool fitsBlock;

  /// Running time in whole minutes, rounded up.
  final int minutes;
}

/// Lists [items] for a block of [blockMinutes] for a child of [ageYears]:
/// age-inappropriate items are left out, items that fit the block come
/// first, then by title. With [blockMinutes] null nothing is filtered on
/// length.
List<ContentChoice> choicesFor(Iterable<ContentItem> items,
    {required int? blockMinutes, required int ageYears}) {
  final out = <ContentChoice>[
    for (final i in items)
      if (i.ageBand.fromYears <= ageYears)
        ContentChoice(
            item: i,
            fitsBlock:
                blockMinutes == null || i.durationMs <= blockMinutes * 60000,
            minutes: (i.durationMs + 59999) ~/ 60000),
  ];
  out.sort((a, b) {
    if (a.fitsBlock != b.fitsBlock) return a.fitsBlock ? -1 : 1;
    return a.item.title.toLowerCase().compareTo(b.item.title.toLowerCase());
  });
  return out;
}

/// The engine's reference for [item]: a file path for local content, the
/// manifest URL for streams.
ContentRef contentRefFor(ContentItem item) => switch (item.locator.kind) {
      ContentLocatorKind.localFile => FileContentRef(item.locator.uri),
      ContentLocatorKind.hls ||
      ContentLocatorKind.dash =>
        StreamContentRef(item.locator.uri),
    };
