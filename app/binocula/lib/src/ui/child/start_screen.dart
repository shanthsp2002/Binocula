/// The child's start screen (design 5.10 "Start", design 8 principle 1:
/// one thing on screen). Avatar, today's ring, Play. When Play is not
/// available the screen stays calm and points at a grown-up; the reason is
/// spelled out only behind the parent gate.
library;

import 'package:binocula_shell/binocula_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../parent/parent_home_screen.dart';
import '../parent/pin_screen.dart';
import '../theme.dart';
import 'content_picker_screen.dart';
import 'preflight_screen.dart';
import 'session_screen.dart';

/// Avatar, ring and Play.
class StartScreen extends StatefulWidget {
  /// Creates the screen.
  const StartScreen({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  DayPlan? _plan;
  StartState? _state;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _replan();
  }

  Future<void> _replan() async {
    try {
      final plan = await widget.services.planToday();
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _state = StartState.fromPlan(plan);
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  Future<void> _openParent() async {
    final opened = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => PinScreen(gate: widget.services.runtime.parentGate)));
    if (opened != true || !mounted) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ParentHomeScreen(services: widget.services)));
    await _replan();
  }

  Future<void> _play() async {
    final plan = _plan;
    final state = _state;
    if (plan == null || state == null || !state.canPlay) return;
    final choice = await Navigator.of(context).push<ContentChoice>(
        MaterialPageRoute(
            builder: (_) => ContentPickerScreen(
                services: widget.services, blockMinutes: state.blockMinutes)));
    if (choice == null || !mounted) return;
    final ready = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => PreflightScreen(
            preflight:
                Preflight.forDevice(widget.services.runtime.deviceGeometry))));
    if (ready != true || !mounted) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => SessionScreen(
            services: widget.services, plan: plan, content: choice.item)));
    await _replan();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.services.child!;
    final state = _state;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ProgressRing(
                    fraction: state?.ringFraction ?? 0,
                    size: 200,
                    color: state?.doneForToday ?? false ? kDone : kPrimary,
                    child: AvatarBadge(avatarId: child.avatar, size: 140),
                  ),
                  const SizedBox(height: 12),
                  Text(child.nickname, style: text.headlineMedium),
                  const SizedBox(height: 32),
                  if (_error != null)
                    const _Calm(
                        key: Key('start-error'),
                        icon: Icons.sentiment_neutral,
                        label: 'Ask a grown-up')
                  else if (state == null)
                    const SizedBox(
                        width: kTouchTarget,
                        height: kTouchTarget,
                        child: CircularProgressIndicator())
                  else if (state.canPlay)
                    BigRoundButton(
                      key: const Key('play'),
                      icon: Icons.play_arrow_rounded,
                      label: 'Play',
                      color: kAccent,
                      size: 144,
                      onPressed: _play,
                    )
                  else if (state.doneForToday)
                    const _Calm(
                        key: Key('done-today'),
                        icon: Icons.emoji_events,
                        label: 'All done today!',
                        color: kDone)
                  else
                    const _Calm(
                        key: Key('needs-parent'),
                        icon: Icons.family_restroom,
                        label: 'Ask a grown-up'),
                ],
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                key: const Key('parent-gate'),
                tooltip: 'For grown-ups',
                icon: const Icon(Icons.lock_outline),
                onPressed: _openParent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A big icon with a short caption; nothing to tap.
class _Calm extends StatelessWidget {
  const _Calm(
      {required this.icon,
      required this.label,
      this.color = kPrimary,
      super.key});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 96, color: color),
          const SizedBox(height: 8),
          Text(label, style: Theme.of(context).textTheme.titleLarge),
        ],
      );
}
