/// The parent gate and the prescription: set a PIN, see why Play is off,
/// enter a prescription, and Play appears for the child.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Key, ListView, Offset;

import 'helpers.dart';

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.byKey(Key('pin-$d')));
    await tester.pump();
  }
  await tester.tap(find.byKey(const Key('pin-ok')));
  await settle(tester);
}

void main() {
  testWidgets('PIN setup, blocker shown, prescription saved, Play appears',
      (tester) async {
    final h = await Harness.boot(tester);
    addTearDown(() => h.dispose(tester));
    await h.withChild();
    await h.pumpApp(tester);
    expect(find.byKey(const Key('needs-parent')), findsOneWidget);

    await tester.tap(find.byKey(const Key('parent-gate')));
    await settle(tester);
    expect(find.text('Choose a grown-up PIN'), findsOneWidget);
    await typePin(tester, '1234');
    expect(find.text('Type it again'), findsOneWidget);
    await typePin(tester, '9999');
    expect(find.text('They did not match. Start again.'), findsOneWidget);
    await typePin(tester, '1234');
    await typePin(tester, '1234');

    expect(find.text("Mia's therapy"), findsOneWidget);
    expect(find.byKey(const Key('blocker-noPrescription')), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-prescription')));
    await settle(tester);
    expect(find.byKey(const Key('Minutes a day-value')), findsOneWidget);
    expect(find.text('45 min'), findsNothing);
    // Mia is 5: the youngest defaults apply.
    expect(find.text('45'), findsOneWidget);
    await tester.tap(find.byKey(const Key('Minutes a day-plus')));
    await tester.pump();
    expect(find.text('50'), findsOneWidget);
    await tester.dragUntilVisible(find.byKey(const Key('save-prescription')),
        find.byType(ListView), const Offset(0, -200));
    await tester.tap(find.byKey(const Key('save-prescription')));
    await settle(tester);

    expect(find.byKey(const Key('blocker-noPrescription')), findsNothing);
    expect(find.text('0 of 50 minutes today'), findsOneWidget);
    expect(h.services.currentPrescription()?.dailyMinutes, 50);

    // Back to the child: Play is available.
    await tester.pageBack();
    await settle(tester);
    expect(find.byKey(const Key('play')), findsOneWidget);
  });

  testWidgets('wrong PINs count down and lock', (tester) async {
    final h = await Harness.boot(tester);
    addTearDown(() => h.dispose(tester));
    await h.withChild();
    await h.services.runtime.parentGate.setPin('2468');
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('parent-gate')));
    await settle(tester);
    expect(find.text('Grown-up PIN'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await typePin(tester, '0000');
    }
    expect(find.text('Wrong PIN. One try left.'), findsOneWidget);
    await typePin(tester, '0000');
    expect(find.textContaining('Locked'), findsOneWidget);
    await typePin(tester, '2468');
    expect(find.textContaining('Locked'), findsOneWidget,
        reason: 'the right pin does not open a locked gate');
    expect(find.text("Mia's therapy"), findsNothing);
  });
}
