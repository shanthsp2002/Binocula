/// The device's own Ed25519 signing key: generated once, seed kept in
/// platform secure storage through `context.secrets`, never in the
/// database. Signs the ledger segments the device pushes.
library;

import 'dart:convert';
import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:cryptography/cryptography.dart';

import 'export_types.dart';

/// Secret-store key of the 32-byte seed, base64.
const String deviceSeedSecret = 'deviceKeySeed';

/// The device identity.
final class DeviceKey {
  DeviceKey._(this._pair, this.publicKey);

  final SimpleKeyPair _pair;

  /// The 32-byte public key.
  final List<int> publicKey;

  /// Base64 of [publicKey], the form sent at pairing.
  String get publicKeyBase64 => base64Encode(publicKey);

  /// Loads the key from [secrets], creating it with [random] (default
  /// secure) the first time.
  static Future<DeviceKey> load(KitSecretStore secrets,
      {Random? random}) async {
    var seedText = await secrets.read(deviceSeedSecret);
    if (seedText == null) {
      final rng = random ?? Random.secure();
      final seed = List<int>.generate(32, (_) => rng.nextInt(256));
      seedText = base64Encode(seed);
      await secrets.write(deviceSeedSecret, seedText);
    }
    final pair = await Ed25519().newKeyPairFromSeed(base64Decode(seedText));
    final pub = await pair.extractPublicKey();
    return DeviceKey._(pair, pub.bytes);
  }

  /// Deletes the seed; the next [load] makes a new identity.
  static Future<void> forget(KitSecretStore secrets) =>
      secrets.delete(deviceSeedSecret);

  /// Signs a segment body.
  Future<SignedSegment> sign(
      Map<String, Object?> body, String deviceKeyId) async {
    final sig =
        await Ed25519().sign(SignedSegment.signedBytesOf(body), keyPair: _pair);
    return SignedSegment(
        body: body,
        deviceKeyId: deviceKeyId,
        signature: base64Encode(sig.bytes));
  }
}

/// Verifies a base64 Ed25519 [signature] over [bytes] with a 32-byte
/// [publicKey]. False for malformed input. Used for clinician prescriptions
/// on the device and, in tests, for device segments on the portal side.
Future<bool> verifyEd25519(
    List<int> bytes, String signature, List<int> publicKey) async {
  if (publicKey.length != 32) return false;
  final List<int> sig;
  try {
    sig = base64Decode(signature);
  } on FormatException {
    return false;
  }
  if (sig.length != 64) return false;
  return Ed25519().verify(bytes,
      signature: Signature(sig,
          publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519)));
}
