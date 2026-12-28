/// The audit log (F5 gate addition): every action that pairs, consents,
/// sends data off the device or receives a prescription, with when and
/// what, kept in the feature store and shown to the parent in settings.
/// Append-only from the feature's side; the parent can read, not edit.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// One audit entry.
final class AuditEntry {
  /// Creates an entry.
  const AuditEntry(
      {required this.at, required this.action, required this.detail});

  /// Parses [toJson].
  factory AuditEntry.fromJson(Map<String, Object?> j) => AuditEntry(
        at: j['at']! as String,
        action: j['action']! as String,
        detail: (j['detail'] as Map?)?.cast<String, Object?>() ??
            const <String, Object?>{},
      );

  /// When (RFC 3339).
  final String at;

  /// `paired`, `unpaired`, `consentGranted`, `consentRevoked`,
  /// `segmentPushed`, `summariesPushed`, `prescriptionReceived`,
  /// `prescriptionRefused`, `syncFailed`, `chainRejected`.
  final String action;

  /// Small facts: counts, ids, a reason. Never clinical content.
  final Map<String, Object?> detail;

  /// JSON form.
  Map<String, Object?> toJson() =>
      <String, Object?>{'at': at, 'action': action, 'detail': detail};
}

/// Append-only log over the feature store (`audit.count`, `audit.<n>`).
final class AuditLog {
  /// Creates a log.
  AuditLog(this.store, this.clock);

  /// Storage.
  final FeatureStore store;

  /// Time source.
  final KitClock clock;

  /// Appends [action] with [detail].
  Future<void> record(String action,
      [Map<String, Object?> detail = const <String, Object?>{}]) async {
    final n = int.tryParse(await store.get('audit.count') ?? '') ?? 0;
    final entry = AuditEntry(
        at: clock.now().toUtc().toIso8601String(),
        action: action,
        detail: detail);
    await store.set('audit.$n', jsonEncode(entry.toJson()));
    await store.set('audit.count', (n + 1).toString());
  }

  /// All entries, oldest first.
  Future<List<AuditEntry>> entries() async {
    final n = int.tryParse(await store.get('audit.count') ?? '') ?? 0;
    final out = <AuditEntry>[];
    for (var i = 0; i < n; i++) {
      final text = await store.get('audit.$i');
      if (text != null) {
        out.add(AuditEntry.fromJson(
            (jsonDecode(text) as Map).cast<String, Object?>()));
      }
    }
    return out;
  }
}
