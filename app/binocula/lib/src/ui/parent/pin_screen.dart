/// The PIN keypad over the shell's [PinFlow] (plan, workstream D): setup
/// with confirmation on first use, unlock afterwards, the Core's lockout
/// shown plainly. Pops `true` when the gate opens.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Keypad and dots.
class PinScreen extends StatefulWidget {
  /// Creates the screen over [gate].
  const PinScreen({required this.gate, super.key});

  /// The Core's parent gate.
  final ParentGate gate;

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  PinFlow? _flow;
  PinOutcome? _last;

  @override
  void initState() {
    super.initState();
    PinFlow.forGate(widget.gate).then((f) {
      if (mounted) setState(() => _flow = f);
    });
  }

  String get _title => switch (_flow?.mode) {
        PinMode.setup => 'Choose a grown-up PIN',
        PinMode.confirm => 'Type it again',
        PinMode.unlock => 'Grown-up PIN',
        null => '',
      };

  String? get _message {
    final flow = _flow;
    if (flow == null) return null;
    return switch (_last) {
      PinOutcome.tooShort => 'Use $minPinLength to $maxPinLength digits',
      PinOutcome.mismatch => 'They did not match. Start again.',
      PinOutcome.wrongPin => flow.failuresLeft == 1
          ? 'Wrong PIN. One try left.'
          : 'Wrong PIN. ${flow.failuresLeft} tries left.',
      PinOutcome.lockedOut => 'Locked for a few minutes. Try again later.',
      PinOutcome.confirmNext ||
      PinOutcome.pinSet ||
      PinOutcome.opened ||
      null =>
        null,
    };
  }

  Future<void> _submit() async {
    final flow = _flow;
    if (flow == null) return;
    final outcome = await flow.submit();
    if (!mounted) return;
    if (outcome == PinOutcome.opened || outcome == PinOutcome.pinSet) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _last = outcome);
  }

  @override
  Widget build(BuildContext context) {
    final flow = _flow;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: flow == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < maxPinLength; i++)
                          Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                                i < flow.length
                                    ? Icons.circle
                                    : Icons.circle_outlined,
                                size: 18,
                                color: i < minPinLength || i < flow.length
                                    ? kInk
                                    : Colors.grey),
                          ),
                      ],
                    ),
                    SizedBox(
                      height: 28,
                      child: Text(_message ?? '',
                          key: const Key('pin-message'),
                          style:
                              text.bodyLarge?.copyWith(color: Colors.red[700])),
                    ),
                    const SizedBox(height: 8),
                    for (final row in const [
                      ['1', '2', '3'],
                      ['4', '5', '6'],
                      ['7', '8', '9'],
                      ['back', '0', 'ok'],
                    ])
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final k in row)
                            Padding(
                              padding: const EdgeInsets.all(6),
                              child: _Key(
                                label: k,
                                enabled: switch (k) {
                                  'ok' => flow.canSubmit,
                                  'back' => flow.length > 0,
                                  _ => !flow.full,
                                },
                                onTap: () {
                                  switch (k) {
                                    case 'ok':
                                      _submit();
                                    case 'back':
                                      setState(flow.backspace);
                                    default:
                                      setState(() => flow.press(k));
                                  }
                                },
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.enabled, required this.onTap});

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 88,
        height: kTouchTarget + 8,
        child: switch (label) {
          'ok' => FilledButton(
              key: const Key('pin-ok'),
              onPressed: enabled ? onTap : null,
              child: const Icon(Icons.check)),
          'back' => OutlinedButton(
              key: const Key('pin-back'),
              onPressed: enabled ? onTap : null,
              child: const Icon(Icons.backspace_outlined)),
          _ => OutlinedButton(
              key: Key('pin-$label'),
              onPressed: enabled ? onTap : null,
              child: Text(label,
                  style: const TextStyle(fontSize: 24, color: kInk))),
        },
      );
}
