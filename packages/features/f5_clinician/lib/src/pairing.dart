/// Pairing with a clinician and the parent's consent (design: one-time
/// pairing code, consent captured and revocable; requirements C1, R4).
///
/// Identity stays with the clinic. The device learns only an opaque pairing
/// id, the clinician's signing key and a display name; the portal learns
/// the device's public key. Nothing about the child beyond the nickname
/// profile ever crosses, and nothing crosses at all until the parent
/// consents.
library;

import 'dart:convert';

/// Alphabet of a pairing code: Crockford base32, which has no I, L, O or
/// U, so a parent cannot misread a code read out in clinic.
const String pairingAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// Length of a code's body, before the check character.
const int pairingBodyLength = 7;

/// Modulus of the check sum: a prime just under the alphabet size, so no
/// weight or difference can divide it.
const int checkModulus = 31;

/// A one-time pairing code `XXXX-XXXX`: seven body characters and one
/// check character, so a mistyped code is caught before any network call.
final class PairingCode {
  const PairingCode._(this.normalized);

  /// The eight characters, upper case, no separator.
  final String normalized;

  /// Parses what a parent typed: case, spaces and dashes are ignored,
  /// `O` reads as `0` and `I` or `L` as `1`. Returns null for anything
  /// that is not eight alphabet characters with a valid check character.
  static PairingCode? parse(String text) {
    final cleaned = text
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    if (cleaned.length != pairingBodyLength + 1) return null;
    for (final ch in cleaned.split('')) {
      if (!pairingAlphabet.contains(ch)) return null;
    }
    if (checkCharacter(cleaned.substring(0, pairingBodyLength)) !=
        cleaned[pairingBodyLength]) {
      return null;
    }
    return PairingCode._(cleaned);
  }

  /// Builds a code from a seven-character [body] (portal side and tests).
  static PairingCode fromBody(String body) {
    if (body.length != pairingBodyLength) {
      throw ArgumentError.value(body, 'body', 'must be 7 characters');
    }
    for (final ch in body.split('')) {
      if (!pairingAlphabet.contains(ch)) {
        throw ArgumentError.value(body, 'body', 'not in the alphabet');
      }
    }
    return PairingCode._(body + checkCharacter(body));
  }

  /// The check character for [body]: position-weighted sum modulo the
  /// prime 31. Catches every single-character error and every adjacent
  /// swap, except those that exchange `0` and `Z` (31 apart), which the
  /// portal's one-time redemption still refuses.
  static String checkCharacter(String body) {
    var sum = 0;
    for (var i = 0; i < body.length; i++) {
      sum += (i + 1) * pairingAlphabet.indexOf(body[i]);
    }
    return pairingAlphabet[sum % checkModulus];
  }

  /// `XXXX-XXXX` for display.
  String get display =>
      '${normalized.substring(0, 4)}-${normalized.substring(4)}';
}

/// What the device keeps after pairing. Stored as JSON under `pairing` in
/// the feature store; the bearer token lives in secure storage, not here.
final class PairingRecord {
  /// Creates a record.
  const PairingRecord({
    required this.pairingId,
    required this.clinicianKeyId,
    required this.clinicianPublicKey,
    required this.clinicianDisplayName,
    required this.deviceKeyId,
    required this.pairedAt,
  });

  /// Parses [toJson].
  factory PairingRecord.fromJson(Map<String, Object?> j) => PairingRecord(
        pairingId: j['pairingId']! as String,
        clinicianKeyId: j['clinicianKeyId']! as String,
        clinicianPublicKey: j['clinicianPublicKey']! as String,
        clinicianDisplayName: j['clinicianDisplayName']! as String,
        deviceKeyId: j['deviceKeyId']! as String,
        pairedAt: j['pairedAt']! as String,
      );

  /// Opaque id of this device-clinician link at the portal.
  final String pairingId;

  /// Identifier of the clinician's signing key (`signedBy` in
  /// prescriptions).
  final String clinicianKeyId;

  /// The clinician's 32-byte Ed25519 public key, base64.
  final String clinicianPublicKey;

  /// Shown to the parent ("Dr Rao, City Eye Clinic").
  final String clinicianDisplayName;

  /// Identifier the portal gave this device's key.
  final String deviceKeyId;

  /// When pairing completed (RFC 3339).
  final String pairedAt;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'pairingId': pairingId,
        'clinicianKeyId': clinicianKeyId,
        'clinicianPublicKey': clinicianPublicKey,
        'clinicianDisplayName': clinicianDisplayName,
        'deviceKeyId': deviceKeyId,
        'pairedAt': pairedAt,
      };

  /// Text form for the store.
  String encode() => jsonEncode(toJson());
}

/// Current version of the consent text. Stored with the record so a later
/// change of wording asks the parent again.
const int consentTextVersion = 1;

/// What the parent agreed to share. The ledger is the treatment record and
/// is the minimum a clinician needs; the rest is opt-in.
final class ConsentRecord {
  /// Creates a record.
  const ConsentRecord({
    required this.textVersion,
    required this.grantedAt,
    required this.shareLedger,
    required this.shareDailySummaries,
    this.revokedAt,
  });

  /// Parses [toJson].
  factory ConsentRecord.fromJson(Map<String, Object?> j) => ConsentRecord(
        textVersion: j['textVersion']! as int,
        grantedAt: j['grantedAt']! as String,
        shareLedger: j['shareLedger']! as bool,
        shareDailySummaries: j['shareDailySummaries']! as bool,
        revokedAt: j['revokedAt'] as String?,
      );

  /// Version of the wording the parent saw.
  final int textVersion;

  /// When granted (RFC 3339).
  final String grantedAt;

  /// Push the dose ledger (sessions, pauses, adverse-event reports).
  final bool shareLedger;

  /// Also push the Core's daily summaries.
  final bool shareDailySummaries;

  /// When revoked, or null while in force.
  final String? revokedAt;

  /// True when sync may run: granted on the current wording, not revoked,
  /// and at least the ledger is shared.
  bool get active =>
      revokedAt == null && textVersion == consentTextVersion && shareLedger;

  /// A revoked copy.
  ConsentRecord revoke(String at) => ConsentRecord(
        textVersion: textVersion,
        grantedAt: grantedAt,
        shareLedger: shareLedger,
        shareDailySummaries: shareDailySummaries,
        revokedAt: at,
      );

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'textVersion': textVersion,
        'grantedAt': grantedAt,
        'shareLedger': shareLedger,
        'shareDailySummaries': shareDailySummaries,
        if (revokedAt != null) 'revokedAt': revokedAt,
      };

  /// Text form for the store.
  String encode() => jsonEncode(toJson());
}
