/// Secure storage abstraction and the per-install keys (design section 5.8).
///
/// On device, [KeyStore] is implemented over the platform keychain or
/// keystore by the app package; the Core only knows this interface. The
/// values kept here are small: the database key, the ledger chain head and
/// the parent-gate PIN hash. Nothing here is ever written to the database.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Minimal secure key-value storage.
abstract interface class KeyStore {
  /// Reads a value, or null when absent.
  Future<String?> read(String key);

  /// Writes a value, replacing any previous one.
  Future<void> write(String key, String value);

  /// Removes a value; no error if absent.
  Future<void> delete(String key);
}

/// In-memory [KeyStore] for tests and for the kill-test harness.
final class InMemoryKeyStore implements KeyStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  /// Snapshot for assertions.
  Map<String, String> snapshot() => Map<String, String>.unmodifiable(_values);
}

/// Keys the Core stores in the [KeyStore].
abstract final class KeyStoreKeys {
  /// 32 random bytes, hex, generated once per install: database key and
  /// chain binding.
  static const String installKey = 'core.installKey';

  /// `<lastSeq>:<lastHash>` mirror of the ledger head.
  static const String ledgerHead = 'core.ledgerHead';

  /// Parent gate record (`<iterations>:<saltHex>:<hashHex>`).
  static const String parentPin = 'core.parentPin';
}

/// The install key and the fingerprint derived from it.
final class InstallKeys {
  InstallKeys._(this.keyHex);

  /// Hex-encoded 32-byte install key. Used as the SQLCipher key.
  final String keyHex;

  /// `SHA-256(keyHex)` in lower-case hex; the value that binds the ledger
  /// chain to this install (`LEDGER_HASHING.md`, Genesis).
  String get fingerprint => sha256.convert(utf8.encode(keyHex)).toString();

  /// Loads the install key from [store], creating it with [random] (default
  /// [Random.secure]) on first launch.
  static Future<InstallKeys> load(KeyStore store, {Random? random}) async {
    final existing = await store.read(KeyStoreKeys.installKey);
    if (existing != null) return InstallKeys._(existing);
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await store.write(KeyStoreKeys.installKey, hex);
    return InstallKeys._(hex);
  }
}
