/// The parent PIN screens as a model over the Core's [ParentGate] (plan,
/// workstream D): first-run setup with confirmation, and unlock with the
/// Core's lockout surfaced in plain terms.
///
/// The screen shows a keypad and a row of dots; this model holds the digits
/// and the outcome of each submit. Nothing about hashing or lockout is here:
/// the gate owns that (design 5.8).
library;

import 'package:binocula_core/binocula_core.dart';

/// Shortest PIN the gate accepts.
const int minPinLength = 4;

/// Longest PIN the gate accepts.
const int maxPinLength = 6;

/// Which screen the model is driving.
enum PinMode {
  /// No PIN yet: the parent chooses one.
  setup,

  /// The parent types the new PIN again.
  confirm,

  /// A PIN exists: the parent unlocks.
  unlock,
}

/// What a submit produced.
enum PinOutcome {
  /// Fewer than [minPinLength] digits.
  tooShort,

  /// Setup: first entry accepted, now confirm it.
  confirmNext,

  /// Setup: the confirmation differed; start over.
  mismatch,

  /// Setup: the PIN is stored and the gate is open.
  pinSet,

  /// Unlock: the PIN matched.
  opened,

  /// Unlock: wrong PIN; [PinFlow.failuresLeft] says how many tries remain.
  wrongPin,

  /// Unlock: locked out; [PinFlow.lockedUntil] says until when.
  lockedOut,
}

/// Keypad state over the gate.
final class PinFlow {
  /// Creates a flow over [gate] in [mode].
  PinFlow(this.gate, {required PinMode mode}) : _mode = mode;

  /// The Core's gate.
  final ParentGate gate;

  PinMode _mode;
  String _digits = '';
  String? _firstEntry;
  int _failures = 0;

  /// Current mode.
  PinMode get mode => _mode;

  /// Digits typed so far, for the dots.
  int get length => _digits.length;

  /// Whether another digit fits.
  bool get full => _digits.length >= maxPinLength;

  /// Whether submit can be pressed.
  bool get canSubmit => _digits.length >= minPinLength;

  /// Wrong attempts the gate still allows before locking.
  int get failuresLeft => ParentGate.maxFailures - _failures;

  /// When the lockout ends, or null.
  DateTime? get lockedUntil => gate.lockedUntil;

  /// Decides the starting mode from whether a PIN exists.
  static Future<PinFlow> forGate(ParentGate gate) async => PinFlow(gate,
      mode: await gate.isConfigured ? PinMode.unlock : PinMode.setup);

  /// Appends [digit] (a single character 0 to 9) if there is room.
  void press(String digit) {
    if (digit.length != 1 || !RegExp(r'^[0-9]$').hasMatch(digit)) {
      throw ArgumentError.value(digit, 'digit', 'one digit 0 to 9');
    }
    if (!full) _digits += digit;
  }

  /// Removes the last digit.
  void backspace() {
    if (_digits.isNotEmpty) _digits = _digits.substring(0, _digits.length - 1);
  }

  /// Clears the digits.
  void clear() => _digits = '';

  /// Submits the digits. Always clears them; the outcome says what to show.
  Future<PinOutcome> submit() async {
    final pin = _digits;
    _digits = '';
    if (pin.length < minPinLength) return PinOutcome.tooShort;
    switch (_mode) {
      case PinMode.setup:
        _firstEntry = pin;
        _mode = PinMode.confirm;
        return PinOutcome.confirmNext;
      case PinMode.confirm:
        if (pin != _firstEntry) {
          _firstEntry = null;
          _mode = PinMode.setup;
          return PinOutcome.mismatch;
        }
        await gate.setPin(pin);
        _firstEntry = null;
        _mode = PinMode.unlock;
        return PinOutcome.pinSet;
      case PinMode.unlock:
        switch (await gate.verify(pin)) {
          case GateResult.opened:
            _failures = 0;
            return PinOutcome.opened;
          case GateResult.wrongPin:
            _failures++;
            return PinOutcome.wrongPin;
          case GateResult.lockedOut:
            _failures = ParentGate.maxFailures;
            return PinOutcome.lockedOut;
          case GateResult.notConfigured:
            _mode = PinMode.setup;
            return PinOutcome.mismatch;
        }
    }
  }
}
