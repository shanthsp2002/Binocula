/// The child profile form, as a model the screen renders (plan, workstream
/// D: nickname, avatar, birth month and year, amblyopic eye).
///
/// Validation lives here so that the Flutter screen holds no rules and the
/// rules are tested headless. The profile stores no name beyond a nickname,
/// no photo (avatars are bundled illustrations) and age as month and year
/// only (design 1.2, privacy by construction).
library;

import 'package:binocula_core/binocula_core.dart';

/// Identifiers of the bundled avatar illustrations, in display order. The
/// app maps each to an asset; the Core stores only the id.
const List<String> avatarIds = <String>[
  'fox',
  'owl',
  'panda',
  'rabbit',
  'turtle',
  'whale',
  'tiger',
  'penguin',
];

/// Longest nickname accepted.
const int maxNicknameLength = 20;

/// Youngest age the therapy is designed for, years (design A3).
const int minChildAgeYears = 3;

/// Oldest age the therapy is designed for, years.
const int maxChildAgeYears = 16;

/// What is wrong with a draft.
enum ChildDraftError {
  /// Nickname empty or only spaces.
  nicknameEmpty,

  /// Nickname longer than [maxNicknameLength].
  nicknameTooLong,

  /// Avatar not one of [avatarIds].
  avatarUnknown,

  /// Birth month outside 1 to 12.
  birthMonthInvalid,

  /// Birth date in the future or the child older than [maxChildAgeYears].
  birthYearInvalid,

  /// Child younger than [minChildAgeYears]; shown as a warning the parent
  /// can override, not a hard stop, since the clinician decides.
  youngerThanDesignedFor,

  /// No eye chosen.
  eyeMissing,
}

/// The form's state. Immutable; the screen keeps the latest copy.
final class ChildDraft {
  /// Creates a draft, empty by default.
  const ChildDraft(
      {this.nickname = '',
      this.avatar,
      this.birthMonth,
      this.birthYear,
      this.amblyopicEye});

  /// Nickname as typed.
  final String nickname;

  /// Chosen avatar id, or null.
  final String? avatar;

  /// Birth month 1 to 12, or null.
  final int? birthMonth;

  /// Birth year, or null.
  final int? birthYear;

  /// `left` or `right`, or null.
  final String? amblyopicEye;

  /// A copy with the given fields replaced.
  ChildDraft copyWith(
          {String? nickname,
          String? avatar,
          int? birthMonth,
          int? birthYear,
          String? amblyopicEye}) =>
      ChildDraft(
          nickname: nickname ?? this.nickname,
          avatar: avatar ?? this.avatar,
          birthMonth: birthMonth ?? this.birthMonth,
          birthYear: birthYear ?? this.birthYear,
          amblyopicEye: amblyopicEye ?? this.amblyopicEye);

  /// Every problem with the draft at [now]. Empty means it can be saved,
  /// except that [ChildDraftError.youngerThanDesignedFor] is advisory.
  List<ChildDraftError> validate(DateTime now) {
    final errors = <ChildDraftError>[];
    final name = nickname.trim();
    if (name.isEmpty) errors.add(ChildDraftError.nicknameEmpty);
    if (name.length > maxNicknameLength) {
      errors.add(ChildDraftError.nicknameTooLong);
    }
    if (avatar == null || !avatarIds.contains(avatar)) {
      errors.add(ChildDraftError.avatarUnknown);
    }
    final m = birthMonth;
    final y = birthYear;
    if (m == null || m < 1 || m > 12) {
      errors.add(ChildDraftError.birthMonthInvalid);
    }
    if (y == null) {
      errors.add(ChildDraftError.birthYearInvalid);
    } else if (m != null && m >= 1 && m <= 12) {
      final months = (now.year - y) * 12 + (now.month - m);
      if (months < 0 || months > maxChildAgeYears * 12) {
        errors.add(ChildDraftError.birthYearInvalid);
      } else if (months < minChildAgeYears * 12) {
        errors.add(ChildDraftError.youngerThanDesignedFor);
      }
    }
    if (amblyopicEye != 'left' && amblyopicEye != 'right') {
      errors.add(ChildDraftError.eyeMissing);
    }
    return errors;
  }

  /// True when only advisory problems remain.
  bool canSave(DateTime now) =>
      validate(now).every((e) => e == ChildDraftError.youngerThanDesignedFor);

  /// The profile to store. Throws [StateError] unless [canSave].
  ChildProfile toProfile({required String id, required DateTime now}) {
    if (!canSave(now)) {
      throw StateError('draft is not valid: ${validate(now)}');
    }
    return ChildProfile(
        id: id,
        nickname: nickname.trim(),
        avatar: avatar!,
        birthMonth: birthMonth!,
        birthYear: birthYear!,
        amblyopicEye: amblyopicEye!,
        createdAt: now.toUtc().toIso8601String());
  }
}
