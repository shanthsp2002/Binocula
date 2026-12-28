/// Ed25519 signatures over canonical JSON (design section 5.8; requirement
/// S7): how clinician prescriptions are verified and how the Core can check
/// anything a feature signs.
///
/// The signed bytes are `canonicalJson(document minus the signature field)`
/// in UTF-8; the signature is 64 bytes, base64 in the document. Keys are
/// 32-byte Ed25519 public keys. The portal signs with the clinician's key;
/// the Core verifies with the key the parent paired with, which F5 hands
/// over through `PrescriptionSource.publicKeyFor`.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:cryptography/cryptography.dart';

/// The field that carries the detached signature.
const String signatureField = 'signature';

/// The bytes signed for [document]: canonical JSON without [signatureField].
List<int> signedBytes(Map<String, Object?> document) {
  final copy = Map<String, Object?>.of(document)..remove(signatureField);
  return utf8.encode(canonicalJson(copy));
}

/// Verifies [document]'s base64 Ed25519 signature against [publicKey] (32
/// bytes). False for a missing or malformed signature.
Future<bool> verifyDocumentSignature(
    Map<String, Object?> document, List<int> publicKey) async {
  final sig = document[signatureField];
  if (sig is! String || publicKey.length != 32) return false;
  final List<int> sigBytes;
  try {
    sigBytes = base64Decode(sig);
  } on FormatException {
    return false;
  }
  if (sigBytes.length != 64) return false;
  return Ed25519().verify(
    signedBytes(document),
    signature: Signature(sigBytes,
        publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519)),
  );
}

/// Signs [document] with [keyPair] and returns a copy carrying the base64
/// signature. Used by the portal side of tests; the Core never signs
/// prescriptions.
Future<Map<String, Object?>> signDocument(
    Map<String, Object?> document, SimpleKeyPair keyPair) async {
  final sig = await Ed25519().sign(signedBytes(document), keyPair: keyPair);
  return <String, Object?>{
    ...document,
    signatureField: base64Encode(sig.bytes)
  };
}
