/// In session (design 5.10): the engine's texture full screen, a thin
/// ring, a large pause button, nothing else. Background and lock pause the
/// block through the coordinator; the coordinator decides whether a return
/// resumes or ends it (plan, workstream C).
library;

import 'dart:async';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';
import 'content_picker_screen.dart';
import 'finish_screen.dart';

/// Runs one block of [content] under [plan].
class SessionScreen extends StatefulWidget {
  /// Creates the screen.
  const SessionScreen(
      {required this.services,
      required this.plan,
      required this.content,
      super.key});

  /// The services.
  final AppServices services;

  /// Today's plan, with the block minutes and contrast.
  final DayPlan plan;

  /// What to play first.
  final ContentItem content;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen>
    with WidgetsBindingObserver {
  BlockHandle? _handle;
  StreamSubscription<BlockPhase>? _phases;
  StreamSubscription<void>? _ticks;
  Object? _error;
  bool _started = false;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      unawaited(_start(View.of(context).physicalSize));
    }
  }

  Future<void> _start(Size physical) async {
    final w = physical.longestSide.round();
    final h = physical.shortestSide.round();
    try {
      final handle = await widget.services.coordinator.start(BlockRequest(
        plan: widget.plan,
        content: contentRefFor(widget.content),
        contentId: widget.content.id,
        viewportWidthPx: w,
        viewportHeightPx: h,
        brightnessFraction:
            widget.services.runtime.deviceGeometry.brightnessTargetFraction,
      ));
      if (!mounted) {
        await handle.stop();
        return;
      }
      _phases = handle.phases.listen(_onPhase);
      _ticks = handle.ticks.listen((_) {
        if (mounted) setState(() {});
      });
      setState(() => _handle = handle);
      if (handle.phase == BlockPhase.ended) await _onPhase(BlockPhase.ended);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _onPhase(BlockPhase phase) async {
    if (!mounted) return;
    setState(() {});
    switch (phase) {
      case BlockPhase.needsContent:
        await _pickNext();
      case BlockPhase.ended:
        await _finish();
      case BlockPhase.starting:
      case BlockPhase.playing:
      case BlockPhase.paused:
        break;
    }
  }

  Future<void> _pickNext() async {
    final handle = _handle;
    if (handle == null) return;
    final choice = await Navigator.of(context).push<ContentChoice>(
        MaterialPageRoute(
            builder: (_) => ContentPickerScreen(
                services: widget.services, blockMinutes: null)));
    if (!mounted) return;
    if (choice == null) {
      await handle.stop();
    } else {
      await handle.continueWith(contentRefFor(choice.item));
    }
  }

  Future<void> _finish() async {
    if (_finishing || !mounted) return;
    _finishing = true;
    final handle = _handle;
    final minutes = (handle?.engine.attentiveSeconds ?? 0) ~/ 60;
    await Navigator.of(context).pushReplacement<void, void>(MaterialPageRoute(
        builder: (_) => FinishScreen(
            services: widget.services,
            attentiveMinutes: minutes,
            reason: handle?.endReason ?? EndReason.engineError)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final handle = _handle;
    if (handle == null) return;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.inactive:
        unawaited(handle.lifecycle(LifecycleEvent.background));
      case AppLifecycleState.resumed:
        unawaited(handle.lifecycle(LifecycleEvent.foreground));
      case AppLifecycleState.detached:
        unawaited(handle.stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_ticks?.cancel());
    unawaited(_phases?.cancel());
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final handle = _handle;
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sentiment_neutral, size: 96, color: kPrimary),
              const SizedBox(height: 8),
              Text('Ask a grown-up',
                  key: const Key('session-error'),
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Back')),
            ],
          ),
        ),
      );
    }
    if (handle == null) {
      return const Scaffold(
          backgroundColor: Colors.black,
          body: Center(child: CircularProgressIndicator()));
    }
    final paused = handle.phase == BlockPhase.paused;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Texture(
              key: const Key('therapy-texture'),
              textureId: handle.port.textureId),
          Positioned(
            left: 16,
            bottom: 16,
            child: ProgressRing(
                key: const Key('session-ring'),
                fraction: handle.progress,
                size: 56,
                strokeWidth: 6,
                color: Colors.white),
          ),
          if (!paused)
            Positioned(
              right: 16,
              top: 16,
              child: BigRoundButton(
                key: const Key('pause'),
                icon: Icons.pause_rounded,
                label: 'Pause',
                size: 72,
                showLabel: false,
                color: Colors.white24,
                onPressed: () => unawaited(handle.pauseByChild()),
              ),
            ),
          if (paused)
            ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BigRoundButton(
                      key: const Key('resume'),
                      icon: Icons.play_arrow_rounded,
                      label: 'Keep going',
                      color: kAccent,
                      onPressed: () => unawaited(handle.resume()),
                    ),
                    const SizedBox(width: 48),
                    BigRoundButton(
                      key: const Key('stop'),
                      icon: Icons.home_rounded,
                      label: 'All done',
                      color: kPrimary,
                      onPressed: () => unawaited(handle.stop()),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
