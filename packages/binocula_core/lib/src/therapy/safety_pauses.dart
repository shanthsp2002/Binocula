/// Safety pauses (`safety_pause.schema.json`; requirements S2, S7, C6):
/// holds on therapy raised by a parent report, a clinician or the system.
///
/// Features that provide `safetyPauseSource` publish `SafetyPauseRaised`
/// and `SafetyPauseCleared`; the Core listens on the Kernel, persists each
/// pause in `core_safety_pause`, and refuses to start a session while any
/// pause for the child is open ([TherapyGate] in `therapy_gate.dart`). The
/// events carry no child id, so the registry is told whose pauses they are
/// through [SafetyPauseRegistry.childIdFor].
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

import '../kernel/event_bus.dart';
import '../kernel/kernel.dart';
import '../ledger/json_util.dart';
import '../store/database.dart';

/// One pause, schema-shaped.
final class SafetyPause {
  /// Creates a pause.
  const SafetyPause({
    required this.id,
    required this.childId,
    required this.raisedBy,
    required this.reason,
    required this.raisedAt,
    this.note,
    this.clearedBy,
    this.clearedAt,
    this.clearNote,
    this.requiresClinician = false,
  });

  /// Parses the JSON form.
  factory SafetyPause.fromJson(Map<String, Object?> j) => SafetyPause(
        id: j['id']! as String,
        childId: j['childId']! as String,
        raisedBy: j['raisedBy']! as String,
        reason: j['reason']! as String,
        raisedAt: j['raisedAt']! as String,
        note: j['note'] as String?,
        clearedBy: j['clearedBy'] as String?,
        clearedAt: j['clearedAt'] as String?,
        clearNote: j['clearNote'] as String?,
        requiresClinician: (j['requiresClinician'] as bool?) ?? false,
      );

  /// UUID.
  final String id;

  /// The child.
  final String childId;

  /// `parent`, `clinician` or `system`.
  final String raisedBy;

  /// Reason enum value.
  final String reason;

  /// When raised.
  final String raisedAt;

  /// Free text.
  final String? note;

  /// `parent` or `clinician`, once cleared.
  final String? clearedBy;

  /// When cleared.
  final String? clearedAt;

  /// Free text on clearing.
  final String? clearNote;

  /// True if only a clinician may clear it.
  final bool requiresClinician;

  /// True while not cleared.
  bool get isOpen => clearedAt == null;

  /// A copy marked cleared.
  SafetyPause cleared({required String by, required String at, String? note}) =>
      SafetyPause(
        id: id,
        childId: childId,
        raisedBy: raisedBy,
        reason: reason,
        raisedAt: raisedAt,
        note: this.note,
        clearedBy: by,
        clearedAt: at,
        clearNote: note,
        requiresClinician: requiresClinician,
      );

  /// JSON form matching the schema (optional fields omitted when null).
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'childId': childId,
        'raisedBy': raisedBy,
        'reason': reason,
        if (note != null) 'note': note,
        'raisedAt': raisedAt,
        if (clearedBy != null) 'clearedBy': clearedBy,
        if (clearedAt != null) 'clearedAt': clearedAt,
        if (clearNote != null) 'clearNote': clearNote,
        'requiresClinician': requiresClinician,
      };
}

/// Reasons the system marks as clinician-only to clear.
const Set<String> clinicianOnlyReasons = <String>{'acuityDrop'};

/// Persists pauses and answers "is therapy on hold for this child".
final class SafetyPauseRegistry {
  /// Creates a registry. [childIdFor] maps an event to the child it is about
  /// (normally the active child profile).
  SafetyPauseRegistry(this.database, {required this.childIdFor});

  /// The database.
  final CoreDatabase database;

  /// Resolves the child for an event.
  final String Function(BusEvent event) childIdFor;

  /// Starts listening on [kernel] for raise and clear events.
  void attach(Kernel kernel) => kernel.addCoreListener(onEvent);

  /// Applies one event; ignores other types. A clear for an unknown or
  /// already cleared pause is ignored, and a clear by a parent of a
  /// clinician-only pause is ignored too.
  void onEvent(BusEvent event) {
    switch (event.type) {
      case EventType.safetyPauseRaised:
        final p = event.payload;
        final reason = p['reason']! as String;
        final raisedBy = p['raisedBy']! as String;
        final pause = SafetyPause(
          id: p['pauseId']! as String,
          childId: childIdFor(event),
          raisedBy: raisedBy,
          reason: reason,
          raisedAt: event.tsWall,
          note: p['note'] as String?,
          requiresClinician:
              raisedBy == 'system' && clinicianOnlyReasons.contains(reason),
        );
        _write(pause);
      case EventType.safetyPauseCleared:
        final p = event.payload;
        final existing = byId(p['pauseId']! as String);
        if (existing == null || !existing.isOpen) return;
        final by = p['clearedBy']! as String;
        if (existing.requiresClinician && by != 'clinician') return;
        _write(existing.cleared(
            by: by, at: event.tsWall, note: p['note'] as String?));
      default:
        return;
    }
  }

  void _write(SafetyPause pause) {
    database.db.execute(
      'INSERT OR REPLACE INTO core_safety_pause (id, child_id, json, raised_at, cleared_at) VALUES (?, ?, ?, ?, ?)',
      [
        pause.id,
        pause.childId,
        jsonEncode(pause.toJson()),
        pause.raisedAt,
        pause.clearedAt
      ],
    );
  }

  /// The pause with [id], or null.
  SafetyPause? byId(String id) {
    final rows = database.db
        .select('SELECT json FROM core_safety_pause WHERE id = ?', [id]);
    return rows.isEmpty
        ? null
        : SafetyPause.fromJson(jsonDecodeMap(rows.first['json'] as String));
  }

  /// Open pauses for [childId], oldest first.
  List<SafetyPause> open(String childId) => database.db
      .select(
          'SELECT json FROM core_safety_pause WHERE child_id = ? AND cleared_at IS NULL ORDER BY raised_at',
          [childId])
      .map((r) => SafetyPause.fromJson(jsonDecodeMap(r['json'] as String)))
      .toList();

  /// Every pause for [childId], oldest first.
  List<SafetyPause> all(String childId) => database.db
      .select(
          'SELECT json FROM core_safety_pause WHERE child_id = ? ORDER BY raised_at',
          [childId])
      .map((r) => SafetyPause.fromJson(jsonDecodeMap(r['json'] as String)))
      .toList();

  /// True while any pause for [childId] is open.
  bool hasOpen(String childId) => open(childId).isNotEmpty;
}
