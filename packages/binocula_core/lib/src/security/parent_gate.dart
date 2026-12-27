/// The parent gate: a 4 to 6 digit PIN with lockout (design section 5.8).
///
/// The PIN is never stored. A salted PBKDF2-HMAC-SHA256 hash lives in the
/// [KeyStore]. After five consecutive failures the gate locks for five
/// minutes; the lock is held in memory and in the key store so restarting
/// the app does not clear it. Biometrics are a convenience the app may add on
/// top; the Core only knows about the PIN.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:crypto/crypto.dart';

import 'key_store.dart';

/// Outcome of a PIN check.
enum GateResult {
  /// The PIN matched; the gate is open for this interaction.
  opened,

  /// The PIN did not match.
  wrongPin,

  /// Too many failures; [ParentGate.lockedUntil] says when it reopens.
  lockedOut,

  /// No PIN has been set yet; the app must run setup first.
  notConfigured,
}

/// Parent gate state machine.
final class ParentGate {
  /// Creates a gate over [store] using [clock] for lockout timing.
  ParentGate(this.store, this.clock, {Random? random})
      : _random = random ?? Random.secure();

  /// Where the PIN record and the lockout record live.
  final KeyStore store;

  /// Wall clock for the lockout window.
  final KitClock clock;

  final Random _random;

  /// Consecutive failures allowed before locking.
  static const int maxFailures = 5;

  /// How long the gate stays locked.
  static const Duration lockoutDuration = Duration(minutes: 5);

  /// PBKDF2 iteration count. Modest because the input space is small anyway
  /// and the gate is a child barrier, not a cryptographic boundary.
  static const int iterations = 20000;

  static const String _lockKey = 'core.parentPin.lock';

  int _failures = 0;
  DateTime? _lockedUntil;

  /// When the current lockout ends, or null if not locked.
  DateTime? get lockedUntil => _lockedUntil;

  /// True if a PIN record exists.
  Future<bool> get isConfigured async =>
      (await store.read(KeyStoreKeys.parentPin)) != null;

  /// Validates and stores a new PIN. Throws [ArgumentError] unless [pin] is
  /// 4 to 6 ASCII digits. Clears any lockout.
  Future<void> setPin(String pin) async {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      throw ArgumentError.value(pin, 'pin', 'must be 4 to 6 digits');
    }
    final salt =
        Uint8List.fromList(List<int>.generate(16, (_) => _random.nextInt(256)));
    final hash = _pbkdf2(utf8.encode(pin), salt, iterations, 32);
    await store.write(
        KeyStoreKeys.parentPin, '$iterations:${_hex(salt)}:${_hex(hash)}');
    await store.delete(_lockKey);
    _failures = 0;
    _lockedUntil = null;
  }

  /// Checks [pin]. Counts failures, locks after [maxFailures], and resets
  /// the counter on success.
  Future<GateResult> verify(String pin) async {
    await _restoreLock();
    final now = clock.now();
    if (_lockedUntil != null) {
      if (now.isBefore(_lockedUntil!)) return GateResult.lockedOut;
      _lockedUntil = null;
      _failures = 0;
      await store.delete(_lockKey);
    }
    final record = await store.read(KeyStoreKeys.parentPin);
    if (record == null) return GateResult.notConfigured;
    final parts = record.split(':');
    final iters = int.parse(parts[0]);
    final salt = _unhex(parts[1]);
    final expected = parts[2];
    final actual = _hex(_pbkdf2(utf8.encode(pin), salt, iters, 32));
    if (_constantTimeEquals(actual, expected)) {
      _failures = 0;
      return GateResult.opened;
    }
    _failures += 1;
    if (_failures >= maxFailures) {
      _lockedUntil = now.add(lockoutDuration);
      await store.write(_lockKey, _lockedUntil!.toUtc().toIso8601String());
      return GateResult.lockedOut;
    }
    return GateResult.wrongPin;
  }

  /// Loads a persisted lockout (after an app restart).
  Future<void> _restoreLock() async {
    if (_lockedUntil != null) return;
    final persisted = await store.read(_lockKey);
    if (persisted != null) {
      _lockedUntil = DateTime.parse(persisted);
      _failures = maxFailures;
    }
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _unhex(String hex) => Uint8List.fromList(List<int>.generate(
      hex.length ~/ 2,
      (i) => int.parse(hex.substring(2 * i, 2 * i + 2), radix: 16)));
}

/// PBKDF2 with HMAC-SHA256 (RFC 8018), enough for a short PIN.
Uint8List _pbkdf2(
    List<int> password, List<int> salt, int iterations, int length) {
  final mac = Hmac(sha256, password);
  final out = BytesBuilder();
  var block = 1;
  while (out.length < length) {
    final saltBlock = <int>[
      ...salt,
      (block >> 24) & 0xff,
      (block >> 16) & 0xff,
      (block >> 8) & 0xff,
      block & 0xff
    ];
    var u = Uint8List.fromList(mac.convert(saltBlock).bytes);
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = Uint8List.fromList(mac.convert(u).bytes);
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    out.add(t);
    block += 1;
  }
  return Uint8List.fromList(out.toBytes().sublist(0, length));
}
