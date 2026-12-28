/// One-tap symptom reporting and the safety pauses it raises (requirement
/// S2; design section 6, F2).
///
/// A parent reports double vision, a new eye turn, a headache, eye strain,
/// nausea, an acuity change or "other". Every report is an
/// `AdverseEventReported` event. The kinds in [pausingKinds] also raise a
/// `SafetyPauseRaised` that the Core honours until the parent (or a
/// clinician, through F5) clears it. The feature remembers the pauses it
/// raised so the card can list and clear them; the Core's registry is the
/// record of truth for whether therapy may start.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// Report kinds (`AdverseEventReported.kind`).
const List<String> adverseEventKinds = <String>[
  'doubleVision',
  'newEyeTurn',
  'headache',
  'eyeStrain',
  'nausea',
  'acuityChange',
  'other'
];

/// Severities.
const List<String> severities = <String>['mild', 'moderate', 'severe'];

/// Kinds whose report pauses therapy until cleared (S2: double vision, new
/// eye turn, headache). Any report of severity `severe` pauses as well.
const Set<String> pausingKinds = <String>{
  'doubleVision',
  'newEyeTurn',
  'headache'
};

/// Maps a report kind to a `SafetyPauseRaised.reason`.
String pauseReasonFor(String kind) => switch (kind) {
      'doubleVision' || 'newEyeTurn' || 'headache' || 'eyeStrain' => kind,
      'acuityChange' => 'acuityDrop',
      _ => 'other',
    };

/// A pause this feature raised, or heard another feature raise.
final class KnownPause {
  /// Creates a record.
  const KnownPause(
      {required this.pauseId,
      required this.reportId,
      required this.reason,
      required this.raisedAt,
      this.raisedBy = 'parent',
      this.clearedAt});

  /// Parses the stored form.
  factory KnownPause.fromJson(Map<String, Object?> j) => KnownPause(
        pauseId: j['pauseId']! as String,
        reportId: j['reportId'] as String?,
        reason: j['reason']! as String,
        raisedAt: j['raisedAt']! as String,
        raisedBy: (j['raisedBy'] as String?) ?? 'parent',
        clearedAt: j['clearedAt'] as String?,
      );

  /// Pause id.
  final String pauseId;

  /// The report that raised it; null for a pause another feature raised
  /// (for example F6's acuity-drop alert).
  final String? reportId;

  /// `parent`, `clinician` or `system`, as in the event.
  final String raisedBy;

  /// True when only a clinician may clear it. Mirrors the Core's rule
  /// (`clinicianOnlyReasons`): a system-raised acuity drop.
  bool get requiresClinician => raisedBy == 'system' && reason == 'acuityDrop';

  /// Reason.
  final String reason;

  /// When raised.
  final String raisedAt;

  /// When cleared, or null.
  final String? clearedAt;

  /// True while open.
  bool get isOpen => clearedAt == null;

  /// Stored form.
  Map<String, Object?> toJson() => <String, Object?>{
        'pauseId': pauseId,
        if (reportId != null) 'reportId': reportId,
        'raisedBy': raisedBy,
        'reason': reason,
        'raisedAt': raisedAt,
        if (clearedAt != null) 'clearedAt': clearedAt,
      };
}

/// Pauses raised by this feature, in its store under `pause:<id>` plus an
/// index `pauses` of ids.
final class PauseBook {
  /// Creates a book.
  const PauseBook(this.store);

  /// Feature storage.
  final FeatureStore store;

  static const String _indexKey = 'pauses';

  Future<List<String>> _ids() async {
    final raw = await store.get(_indexKey);
    return raw == null
        ? <String>[]
        : (jsonDecode(raw) as List<Object?>).cast<String>();
  }

  /// Saves [p] and indexes it.
  Future<void> save(KnownPause p) async {
    await store.set('pause:${p.pauseId}', jsonEncode(p.toJson()));
    final ids = await _ids();
    if (!ids.contains(p.pauseId)) {
      ids.add(p.pauseId);
      await store.set(_indexKey, jsonEncode(ids));
    }
  }

  /// The pause with [id], or null.
  Future<KnownPause?> byId(String id) async {
    final raw = await store.get('pause:$id');
    return raw == null
        ? null
        : KnownPause.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  /// All pauses, oldest first.
  Future<List<KnownPause>> all() async =>
      [for (final id in await _ids()) (await byId(id))!];

  /// Open pauses, oldest first.
  Future<List<KnownPause>> open() async =>
      (await all()).where((p) => p.isOpen).toList();

  /// Marks [id] cleared at [at]; no-op if unknown.
  Future<void> markCleared(String id, String at) async {
    final p = await byId(id);
    if (p == null || !p.isOpen) return;
    await save(KnownPause(
        pauseId: p.pauseId,
        reportId: p.reportId,
        reason: p.reason,
        raisedAt: p.raisedAt,
        clearedAt: at));
  }
}
