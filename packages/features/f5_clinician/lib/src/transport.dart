/// The boundary to the clinician portal: a small interface of JSON
/// messages, implemented over TLS 1.3 with certificate pinning by the app
/// (design section 5.8) and by an in-memory portal in tests.
///
/// Everything that crosses is listed here. There is no general request
/// method: a feature cannot send anything this file does not name, which
/// is what the security review audits.
library;

import 'export_types.dart';

/// Why a portal call failed, as the sync engine classifies it.
enum PortalFailure {
  /// No network, timeout, TLS failure: retry later with backoff.
  unreachable,

  /// The portal rejected the device token: the pairing is gone.
  unauthorized,

  /// The pairing code was wrong, expired or already used.
  badPairingCode,

  /// The portal found the chain broken: stop pushing and flag it.
  chainRejected,

  /// The portal returned something this version does not understand.
  protocol,
}

/// A failed portal call.
final class PortalException implements Exception {
  /// Creates an exception.
  const PortalException(this.failure, [this.detail]);

  /// Classification.
  final PortalFailure failure;

  /// Human-readable detail for the diagnostic log; never shown to the
  /// child, shown to the parent only as a generic message.
  final String? detail;

  @override
  String toString() =>
      'PortalException(${failure.name}${detail == null ? '' : ': $detail'})';
}

/// What the portal returns when a pairing code is redeemed.
final class PairResponse {
  /// Creates a response.
  const PairResponse({
    required this.pairingId,
    required this.clinicianKeyId,
    required this.clinicianPublicKey,
    required this.clinicianDisplayName,
    required this.deviceKeyId,
    required this.deviceToken,
  });

  /// Opaque id of the link.
  final String pairingId;

  /// Key id the clinician signs prescriptions with.
  final String clinicianKeyId;

  /// 32-byte Ed25519 public key, base64.
  final String clinicianPublicKey;

  /// Name shown to the parent.
  final String clinicianDisplayName;

  /// Id the portal assigned to the device's key.
  final String deviceKeyId;

  /// Bearer token for later calls. Goes to secure storage only.
  final String deviceToken;
}

/// The portal's answer to a pushed segment.
final class PushAck {
  /// Creates an acknowledgement.
  const PushAck({required this.acceptedThroughSeq});

  /// The last `seq` the portal now holds and has verified.
  final int acceptedThroughSeq;
}

/// One item pulled from the portal.
final class PortalItem {
  /// Creates an item.
  const PortalItem({required this.kind, required this.body});

  /// `prescription` (a full `prescription.schema.json` document, signed) or
  /// `note` (a short message from the clinician to the parent).
  final String kind;

  /// The item.
  final Map<String, Object?> body;
}

/// What a pull returns.
final class PullResponse {
  /// Creates a response.
  const PullResponse({required this.items, required this.cursor});

  /// Items newer than the cursor sent, oldest first.
  final List<PortalItem> items;

  /// Cursor to send next time.
  final String cursor;
}

/// The portal, as the device sees it.
abstract interface class PortalTransport {
  /// Redeems [code] and registers [devicePublicKey] (base64 Ed25519).
  Future<PairResponse> pair(String code, String devicePublicKey);

  /// Pushes one signed ledger segment.
  Future<PushAck> pushSegment(String deviceToken, SignedSegment segment);

  /// Pushes daily summaries (`daily_summary.schema.json`), when consented.
  Future<void> pushSummaries(
      String deviceToken, List<Map<String, Object?>> summaries);

  /// Pulls items newer than [cursor] (empty string for everything).
  Future<PullResponse> pull(String deviceToken, String cursor);

  /// Ends the pairing at the portal.
  Future<void> unpair(String deviceToken);
}
