/// What the device signs before it sends: a ledger segment with the
/// device's Ed25519 signature over its canonical JSON, so the portal can
/// tell this install's rows from anyone else's and the chain head cannot
/// be replayed from a different device.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// A [LedgerSegment] body with a detached device signature.
final class SignedSegment {
  /// Creates a signed segment.
  const SignedSegment({
    required this.body,
    required this.deviceKeyId,
    required this.signature,
  });

  /// `LedgerSegment.toJson()`.
  final Map<String, Object?> body;

  /// Which device key signed.
  final String deviceKeyId;

  /// Base64 Ed25519 signature over [signedBytesOf] the body.
  final String signature;

  /// Wire form.
  Map<String, Object?> toJson() => <String, Object?>{
        'body': body,
        'deviceKeyId': deviceKeyId,
        'signature': signature,
      };

  /// The bytes a signature covers: canonical JSON of the body in UTF-8.
  static List<int> signedBytesOf(Map<String, Object?> body) =>
      utf8.encode(canonicalJson(body));
}
