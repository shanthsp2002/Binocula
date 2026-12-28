/// Parental controls: what the child may see in the picker. Set behind
/// the Core's parent gate; applied to every pick.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// The parent's settings.
final class ParentalControls {
  /// Creates controls.
  const ParentalControls({
    required this.maxAgeBand,
    this.blocked = const <String>{},
    this.favourites = const <String>{},
    this.offlineOnly = false,
  });

  /// Parses [toJson]; [fallback] fills a missing age band.
  factory ParentalControls.fromJson(Map<String, Object?> j,
          {required AgeBand fallback}) =>
      ParentalControls(
        maxAgeBand: j['maxAgeBand'] is String
            ? AgeBand.values.byName(j['maxAgeBand']! as String)
            : fallback,
        blocked: ((j['blocked'] as List?) ?? const []).cast<String>().toSet(),
        favourites:
            ((j['favourites'] as List?) ?? const []).cast<String>().toSet(),
        offlineOnly: j['offlineOnly'] as bool? ?? false,
      );

  /// Hide items above this band.
  final AgeBand maxAgeBand;

  /// Item ids the parent hid.
  final Set<String> blocked;

  /// Item ids the parent picked as "their shows" (shown first).
  final Set<String> favourites;

  /// Only downloaded or local items (a data-saving or travel setting).
  final bool offlineOnly;

  /// True when [item] may be shown.
  bool allows(ContentItem item) =>
      !blocked.contains(item.id) && item.ageBand.index <= maxAgeBand.index;

  /// A copy with changes.
  ParentalControls copyWith({
    AgeBand? maxAgeBand,
    Set<String>? blocked,
    Set<String>? favourites,
    bool? offlineOnly,
  }) =>
      ParentalControls(
        maxAgeBand: maxAgeBand ?? this.maxAgeBand,
        blocked: blocked ?? this.blocked,
        favourites: favourites ?? this.favourites,
        offlineOnly: offlineOnly ?? this.offlineOnly,
      );

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'maxAgeBand': maxAgeBand.name,
        'blocked': blocked.toList()..sort(),
        'favourites': favourites.toList()..sort(),
        'offlineOnly': offlineOnly,
      };
}
