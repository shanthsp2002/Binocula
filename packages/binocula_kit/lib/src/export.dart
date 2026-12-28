/// What a feature with the `dataExport` extension point may do (KIT-1.0.md
/// section 4): read the dose ledger in signed-ready segments and the Core's
/// daily summaries, for export or sync, and keep small secrets in platform
/// secure storage through `context.secrets`.
///
/// Data leaving the device is the most sensitive thing a feature can do, so
/// both are gated on the manifest declaration and the Core logs every
/// segment read.
library;

/// A contiguous run of ledger rows, as stored, with the chain head after
/// the last row. Rows are `ledger_event.schema.json` objects; the portal
/// verifies the chain from them with `LEDGER_HASHING.md`.
final class LedgerSegment {
  /// Creates a segment.
  const LedgerSegment({
    required this.installKeyFingerprint,
    required this.rows,
    required this.firstSeq,
    required this.lastSeq,
    required this.lastHash,
    required this.headSeq,
  });

  /// Binds the chain to this install (genesis input).
  final String installKeyFingerprint;

  /// The rows, ascending by `seq`.
  final List<Map<String, Object?>> rows;

  /// `seq` of the first row, or 0 when empty.
  final int firstSeq;

  /// `seq` of the last row, or the cursor when empty.
  final int lastSeq;

  /// Hash of the last row, or the genesis hash when the ledger is empty.
  final String lastHash;

  /// The ledger's current head sequence (how far behind this segment is).
  final int headSeq;

  /// True when nothing was returned.
  bool get isEmpty => rows.isEmpty;

  /// The body a sender signs: everything but the signature.
  Map<String, Object?> toJson() => <String, Object?>{
        'installKeyFingerprint': installKeyFingerprint,
        'firstSeq': firstSeq,
        'lastSeq': lastSeq,
        'lastHash': lastHash,
        'headSeq': headSeq,
        'rows': rows,
      };
}

/// Read access to the ledger for export. Requires `dataExport`.
abstract interface class LedgerExport {
  /// Rows with `seq` greater than [afterSeq], at most [limit].
  Future<LedgerSegment> segmentAfter(int afterSeq, {int limit = 500});

  /// The Core's daily summaries (`daily_summary.schema.json`) for [childId]
  /// on each date from [fromDate] to [toDate] inclusive (`YYYY-MM-DD`).
  Future<List<Map<String, Object?>>> dailySummaries(
      String childId, String fromDate, String toDate);
}

/// Small secrets in platform secure storage, namespaced per feature (keys,
/// tokens). Never for bulk data; values are short strings.
abstract interface class KitSecretStore {
  /// Reads a secret, or null.
  Future<String?> read(String key);

  /// Writes a secret.
  Future<void> write(String key, String value);

  /// Deletes a secret; no error if absent.
  Future<void> delete(String key);
}
