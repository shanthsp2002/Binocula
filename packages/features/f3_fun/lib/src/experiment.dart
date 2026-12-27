/// The experiment arm (requirement A6): fun ships behind a flag and is
/// measured against logged adherence before it is on by default. The app
/// assigns an arm per install; the feature stores it with the date so the
/// analysis can line sessions up with it. The ledger itself is untouched
/// (F3 publishes nothing); F5 exports the arm beside the summaries.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// What the child sees.
enum FunArm {
  /// Core shell only: no companion, no stickers.
  off,

  /// End-of-block stickers and the book, no in-session companion.
  stickersOnly,

  /// Companion and stickers.
  full,
}

/// Stored assignment.
final class FunSettings {
  /// Creates settings.
  const FunSettings({required this.arm, required this.assignedAt});

  /// Parses the stored form.
  factory FunSettings.fromJson(Map<String, Object?> j) => FunSettings(
      arm: FunArm.values.byName(j['arm']! as String),
      assignedAt: j['assignedAt']! as String);

  /// The arm.
  final FunArm arm;

  /// When assigned (ISO 8601).
  final String assignedAt;

  /// True when stickers are granted.
  bool get stickersOn => arm != FunArm.off;

  /// True when the companion appears.
  bool get companionOn => arm == FunArm.full;

  /// Stored form.
  Map<String, Object?> toJson() =>
      <String, Object?>{'arm': arm.name, 'assignedAt': assignedAt};
}

/// Reads and writes the assignment. Until the app assigns one the default
/// is [FunArm.full], the arm the feature exists to test; the flag lets the
/// study turn it down.
final class Experiment {
  /// Creates the helper.
  const Experiment(this.store);

  /// Feature storage.
  final FeatureStore store;

  static const String _key = 'experiment';

  /// Current settings; [fallbackAssignedAt] stamps the default when nothing
  /// is stored.
  Future<FunSettings> load(String fallbackAssignedAt) async {
    final raw = await store.get(_key);
    return raw == null
        ? FunSettings(arm: FunArm.full, assignedAt: fallbackAssignedAt)
        : FunSettings.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  /// Stores [settings].
  Future<void> save(FunSettings settings) =>
      store.set(_key, jsonEncode(settings.toJson()));
}
