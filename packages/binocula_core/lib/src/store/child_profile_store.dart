/// The child profile (`child_profile.schema.json`) and its storage in
/// `core_child_profile`.
///
/// The profile holds the minimum the therapy needs: a nickname and avatar
/// for the child's screens, birth month and year for age-band content, and
/// the amblyopic eye. Never a photo or a full name (COPPA posture, design
/// section 8). Every other Core table references the child's id, so a
/// profile must exist before prescriptions, sessions or pauses are stored.
library;

import 'dart:convert';

import '../ledger/json_util.dart';
import 'database.dart';

/// A child.
final class ChildProfile {
  /// Creates a profile.
  const ChildProfile({
    required this.id,
    required this.nickname,
    required this.avatar,
    required this.birthMonth,
    required this.birthYear,
    required this.amblyopicEye,
    required this.createdAt,
    this.updatedAt,
  });

  /// Parses the JSON form.
  factory ChildProfile.fromJson(Map<String, Object?> j) => ChildProfile(
        id: j['id']! as String,
        nickname: j['nickname']! as String,
        avatar: j['avatar']! as String,
        birthMonth: j['birthMonth']! as int,
        birthYear: j['birthYear']! as int,
        amblyopicEye: j['amblyopicEye']! as String,
        createdAt: j['createdAt']! as String,
        updatedAt: j['updatedAt'] as String?,
      );

  /// UUID.
  final String id;

  /// Shown to the child; not a full name.
  final String nickname;

  /// Bundled avatar identifier.
  final String avatar;

  /// 1 to 12.
  final int birthMonth;

  /// Four-digit year.
  final int birthYear;

  /// `left` or `right`.
  final String amblyopicEye;

  /// Creation timestamp.
  final String createdAt;

  /// Last change, if any.
  final String? updatedAt;

  /// JSON form matching the schema.
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'nickname': nickname,
        'avatar': avatar,
        'birthMonth': birthMonth,
        'birthYear': birthYear,
        'amblyopicEye': amblyopicEye,
        'createdAt': createdAt,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}

/// Reads and writes `core_child_profile`.
final class ChildProfileStore {
  /// Creates a store.
  const ChildProfileStore(this.database);

  /// The database.
  final CoreDatabase database;

  /// Inserts or replaces [c].
  void save(ChildProfile c) => database.db.execute(
        'INSERT OR REPLACE INTO core_child_profile (id, json, created_at, updated_at) VALUES (?, ?, ?, ?)',
        [c.id, jsonEncode(c.toJson()), c.createdAt, c.updatedAt],
      );

  /// The profile with [id], or null.
  ChildProfile? byId(String id) {
    final rows = database.db
        .select('SELECT json FROM core_child_profile WHERE id = ?', [id]);
    return rows.isEmpty
        ? null
        : ChildProfile.fromJson(jsonDecodeMap(rows.first['json'] as String));
  }

  /// All profiles, oldest first.
  List<ChildProfile> all() => database.db
      .select('SELECT json FROM core_child_profile ORDER BY created_at')
      .map((r) => ChildProfile.fromJson(jsonDecodeMap(r['json'] as String)))
      .toList();
}
