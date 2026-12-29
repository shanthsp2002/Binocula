/// First run: the parent sets the child up and lands on the start screen,
/// which stays calm because there is no prescription yet.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, Icons, Key, ListView, Offset;

import 'helpers.dart';

void main() {
  testWidgets('setup creates the child and shows the calm start screen',
      (tester) async {
    final h = await Harness.boot(tester);
    addTearDown(() => h.dispose(tester));
    await h.pumpApp(tester);

    expect(find.text('Welcome to Binocula'), findsOneWidget);
    final save = find.byKey(const Key('save-child'));
    final list = find.byType(ListView);
    await tester.dragUntilVisible(save, list, const Offset(0, -200));
    expect(tester.widget<FilledButton>(save).onPressed, isNull,
        reason: 'nothing filled in yet');
    await tester.dragUntilVisible(
        find.byKey(const Key('nickname')), list, const Offset(0, 200));

    await tester.enterText(find.byKey(const Key('nickname')), 'Mia');
    await tester.tap(find.byKey(const Key('avatar-fox')));
    await tester.pump();
    await tester.dragUntilVisible(
        find.text('Left eye'), list, const Offset(0, -200));
    await tester.tap(find.text('Left eye'));
    await tester.pump();
    await tester.dragUntilVisible(save, list, const Offset(0, -200));
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    await tester.tap(save);
    await settle(tester);

    expect(h.services.child?.nickname, 'Mia');
    expect(h.services.child?.avatar, 'fox');
    expect(h.services.child?.amblyopicEye, 'left');
    expect(h.services.features, isNotNull, reason: 'features load after setup');
    expect(find.text('Mia'), findsOneWidget);
    expect(find.byKey(const Key('needs-parent')), findsOneWidget);
    expect(find.byKey(const Key('play')), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });
}
