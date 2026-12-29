/// A whole block from the child's point of view: Play, pick a show, the
/// pre-flight taps, the engine texture on screen, pause and resume, stop,
/// the finish moment, and the ledger showing the dose.
library;

import 'package:binocula/src/ui/theme.dart';
import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart' show EventType;
import 'package:binocula_shell/binocula_shell.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Key, Texture;

import 'helpers.dart';

void main() {
  testWidgets('play, pick, preflight, session, pause, resume, stop, finish',
      (tester) async {
    final h = await Harness.boot(tester);
    addTearDown(() => h.dispose(tester));
    await h.withChild();
    h.withPrescription();
    await h.withShow();
    await h.pumpApp(tester);

    await tester.tap(find.byKey(const Key('play')));
    await settle(tester);
    expect(find.text('What shall we watch?'), findsOneWidget);
    expect(find.text('Space Pups'), findsOneWidget);
    await tester.tap(find.byKey(Key('content-$showId')));
    await settle(tester);

    expect(find.text('Ready?'), findsOneWidget);
    final go = find.byKey(const Key('preflight-go'));
    expect(tester.widget<BigRoundButton>(go).onPressed, isNull);
    for (final s in PreflightStep.values) {
      await tester.tap(find.byKey(Key('preflight-${s.name}')));
      await tester.pump();
    }
    expect(find.textContaining('cm away'), findsOneWidget);
    await tester.tap(go);
    await settle(tester);

    // In session: the engine's texture, a ring and a pause button.
    expect(h.engines, hasLength(1));
    final engine = h.engines.single;
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 42);
    expect(find.byKey(const Key('pause')), findsOneWidget);
    expect(engine.loaded, isA<FileContentRef>());
    expect(engine.calls, contains('play'));
    final handle = h.services.coordinator.current!;
    expect(handle.phase, BlockPhase.playing);

    // A minute of playback.
    // One second of playback per report; the fake engine's own `second`
    // helper waits on zero-delay timers, which fake time only fires when
    // the tester pumps, so the reports are pushed and pumped directly.
    for (var s = 1; s <= 60; s++) {
      h.clock.advance(const Duration(seconds: 1));
      engine.report(EngineStatsReport(
          positionMs: s * 1000, frameTimeP95Ms: 12.0, droppedFrames: 0));
      await tester.pump();
    }
    await settle(tester);
    expect(handle.engine.attentiveSeconds, 60);

    await tester.tap(find.byKey(const Key('pause')));
    await settle(tester);
    expect(handle.phase, BlockPhase.paused);
    expect(find.byKey(const Key('resume')), findsOneWidget);
    expect(find.byKey(const Key('stop')), findsOneWidget);
    expect(engine.calls.last, 'pause');

    await tester.tap(find.byKey(const Key('resume')));
    await settle(tester);
    expect(handle.phase, BlockPhase.playing);
    expect(engine.calls.last, 'play');

    await tester.tap(find.byKey(const Key('pause')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('stop')));
    await settle(tester);

    expect(handle.phase, BlockPhase.ended);
    expect(handle.endReason, EndReason.childStopped);
    expect(engine.disposed, isTrue);
    expect(find.byKey(const Key('finish-title')), findsOneWidget);
    expect(find.text('Well done!'), findsOneWidget);
    expect(find.text('1 minutes'), findsOneWidget);

    await tester.tap(find.byKey(const Key('finish-home')));
    await settle(tester);
    expect(find.byKey(const Key('play')), findsOneWidget,
        reason: 'the day is not done; the start screen replans');

    await h.services.runtime.ledger.flush();
    final types =
        h.services.runtime.ledger.allEvents().map((e) => e.type).toSet();
    expect(
        types,
        containsAll([
          EventType.sessionStarted,
          EventType.sessionTick,
          EventType.sessionPaused,
          EventType.sessionResumed,
          EventType.sessionEnded,
        ]));
  });

  testWidgets('background pauses the block and a quick return resumes it',
      (tester) async {
    final h = await Harness.boot(tester);
    addTearDown(() => h.dispose(tester));
    await h.withChild();
    h.withPrescription();
    await h.withShow();
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('play')));
    await settle(tester);
    await tester.tap(find.byKey(Key('content-$showId')));
    await settle(tester);
    for (final s in PreflightStep.values) {
      await tester.tap(find.byKey(Key('preflight-${s.name}')));
    }
    await tester.pump();
    await tester.tap(find.byKey(const Key('preflight-go')));
    await settle(tester);
    final handle = h.services.coordinator.current!;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await settle(tester);
    expect(handle.phase, BlockPhase.paused);
    expect(handle.pauseCause, PauseCause.background);

    h.clock.advance(const Duration(minutes: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(handle.phase, BlockPhase.playing);
  });
}
