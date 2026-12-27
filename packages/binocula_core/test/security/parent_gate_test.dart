/// Tests for the parent gate PIN, lockout and persistence, and for the
/// install key fingerprint.
library;

import 'dart:math';

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryKeyStore store;
  late FakeClock clock;
  late ParentGate gate;

  setUp(() {
    store = InMemoryKeyStore();
    clock = FakeClock();
    gate = ParentGate(store, clock, random: Random(1));
  });

  test('not configured until a PIN is set', () async {
    expect(await gate.isConfigured, isFalse);
    expect(await gate.verify('1234'), GateResult.notConfigured);
  });

  test('rejects malformed PINs', () async {
    expect(() => gate.setPin('123'), throwsArgumentError);
    expect(() => gate.setPin('1234567'), throwsArgumentError);
    expect(() => gate.setPin('12a4'), throwsArgumentError);
  });

  test('correct PIN opens, wrong PIN does not, and the PIN is not stored',
      () async {
    await gate.setPin('4711');
    expect(store.snapshot()[KeyStoreKeys.parentPin], isNot(contains('4711')));
    expect(await gate.verify('4711'), GateResult.opened);
    expect(await gate.verify('0000'), GateResult.wrongPin);
  });

  test('locks after five failures for five minutes, and persists the lock',
      () async {
    await gate.setPin('4711');
    for (var i = 0; i < 4; i++) {
      expect(await gate.verify('0000'), GateResult.wrongPin);
    }
    expect(await gate.verify('0000'), GateResult.lockedOut);
    expect(await gate.verify('4711'), GateResult.lockedOut,
        reason: 'even the right PIN is refused while locked');
    // A fresh gate (app restart) sees the persisted lock.
    final restarted = ParentGate(store, clock);
    expect(await restarted.verify('4711'), GateResult.lockedOut);
    clock.advance(const Duration(minutes: 5, seconds: 1));
    expect(await restarted.verify('4711'), GateResult.opened);
  });

  test('a success resets the failure counter', () async {
    await gate.setPin('4711');
    for (var i = 0; i < 4; i++) {
      await gate.verify('0000');
    }
    expect(await gate.verify('4711'), GateResult.opened);
    for (var i = 0; i < 4; i++) {
      expect(await gate.verify('0000'), GateResult.wrongPin);
    }
  });

  test('install key is created once and the fingerprint is stable', () async {
    final a = await InstallKeys.load(store, random: Random(7));
    final b = await InstallKeys.load(store, random: Random(8));
    expect(a.keyHex, b.keyHex);
    expect(a.keyHex.length, 64);
    expect(a.fingerprint, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(a.fingerprint, b.fingerprint);
  });
}
