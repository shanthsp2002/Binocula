/// The parent's one-tap checklist before a block (design 5.10
/// "Pre-flight"), drawn from the shell's [Preflight]. Pops `true` when
/// every step is checked and Go is tapped.
library;

import 'package:binocula_shell/binocula_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Glasses, distance, brightness, landscape.
class PreflightScreen extends StatefulWidget {
  /// Creates the screen over [preflight].
  const PreflightScreen({required this.preflight, super.key});

  /// The checklist.
  final Preflight preflight;

  @override
  State<PreflightScreen> createState() => _PreflightScreenState();
}

class _PreflightScreenState extends State<PreflightScreen> {
  Preflight get _p => widget.preflight;

  (IconData, String) _describe(PreflightStep s) => switch (s) {
        PreflightStep.glassesOn => (
            Icons.visibility,
            _p.inViewer ? 'Viewer on' : 'Red and blue glasses on'
          ),
        PreflightStep.distance => (
            Icons.straighten,
            _p.inViewer
                ? 'Viewer at ${_p.distanceCm.toStringAsFixed(1)} cm'
                : 'Prop it up ${_p.distanceCm.round()} cm away'
          ),
        PreflightStep.brightness => (
            Icons.brightness_6,
            _p.brightnessFraction == null
                ? 'Brightness to a comfortable middle'
                : 'Brightness to ${(_p.brightnessFraction! * 100).round()} percent'
          ),
        PreflightStep.landscape => (Icons.screen_rotation, 'Turn it sideways'),
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ready?')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final s in _p.steps)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _StepTile(
                  key: Key('preflight-${s.name}'),
                  icon: _describe(s).$1,
                  label: _describe(s).$2,
                  done: _p.isDone(s),
                  onTap: () => setState(() => _p.toggle(s)),
                ),
              ),
            const SizedBox(height: 16),
            Center(
              child: BigRoundButton(
                key: const Key('preflight-go'),
                icon: Icons.play_arrow_rounded,
                label: 'Go',
                color: kAccent,
                onPressed:
                    _p.complete ? () => Navigator.of(context).pop(true) : null,
              ),
            ),
          ],
        ),
      );
}

class _StepTile extends StatelessWidget {
  const _StepTile(
      {required this.icon,
      required this.label,
      required this.done,
      required this.onTap,
      super.key});

  final IconData icon;
  final String label;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: done ? kDone.withValues(alpha: 0.15) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: kTouchTarget + 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 36, color: kPrimary),
                const SizedBox(width: 16),
                Expanded(
                    child: Text(label,
                        style: Theme.of(context).textTheme.titleMedium)),
                AnimatedSwitcher(
                  duration: kAnimation,
                  child: Icon(
                      done ? Icons.check_circle : Icons.radio_button_unchecked,
                      key: ValueKey(done),
                      size: 32,
                      color: done ? kDone : Colors.grey),
                ),
              ],
            ),
          ),
        ),
      );
}
