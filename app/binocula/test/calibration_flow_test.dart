/// F1's view end to end: from the features screen through the wizard on an
/// unknown device, the record reaching the capability and the ledger, and
/// the corrected screen size reaching the Core's geometry.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart' show EventType;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Key, ListView, Offset, Text;

import 'helpers.dart';

/// Types [digits] and taps OK.
Future<void> typePin(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.byKey(Key('pin-$d')));
    await tester.pump();
  }
  await tester.tap(find.byKey(const Key('pin-ok')));
  await settle(tester);
}

/// Taps "It matches" on the screen-size step; the outline can push the
/// button below the tester's small viewport, so scroll to it first.
Future<void> tapCardDone(WidgetTester tester) async {
  final done = find.byKey(const Key('card-done'));
  await tester.ensureVisible(done);
  await tester.pump();
  await tester.tap(done);
  await tester.pump();
}

/// Through the gate (setting the PIN) to the features screen.
Future<void> openFeatures(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('parent-gate')));
  await settle(tester);
  await typePin(tester, '1234');
  await typePin(tester, '1234');
  final nav = find.byKey(const Key('nav-features'));
  // The drag builds the tile (it may sit in the list's cache extent, past
  // the viewport); ensureVisible then scrolls it fully on screen.
  await tester.dragUntilVisible(
      nav, find.byType(ListView), const Offset(0, -200));
  await tester.ensureVisible(nav);
  await tester.pump();
  await tester.tap(nav);
  await settle(tester);
}

void main() {
  testWidgets('calibrating corrects an unknown device and records it',
      (tester) async {
    final h = await Harness.boot(tester, device: unknownPhone);
    addTearDown(() => h.dispose(tester));
    await h.withChild();
    h.withPrescription();
    await h.pumpApp(tester);
    expect(h.services.runtime.deviceGeometry.source,
        GeometrySource.computedUnconfirmed);

    await openFeatures(tester);
    expect(find.text('Not calibrated yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('calibrate')));
    await settle(tester);

    expect(find.text('Which glasses?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('glasses-red_cyan_standard')));
    await tester.pump();
    expect(find.text('Look through the red side'), findsOneWidget);
    await tester.tap(find.byKey(const Key('patch-7')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('patch-9')));
    await tester.pump();
    expect(find.text('Look through the cyan side'), findsOneWidget);
    await tester.tap(find.byKey(const Key('patch-8')));
    await tester.pump();
    expect(find.byKey(const Key('calibration-warning')), findsNothing);
    expect(find.text('Check: red side again'), findsOneWidget);
    await tester.tap(find.byKey(const Key('skip-verify')));
    await tester.pump();

    expect(find.text('Brightness'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget,
        reason: 'no peak luminance known: the fallback fraction');
    await tester.tap(find.byKey(const Key('brightness-keep')));
    await tester.pump();

    expect(find.text('Screen size'), findsOneWidget);
    expect(find.text('Matches what the device reports'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byKey(const Key('card-wider')));
      await tester.pump();
    }
    expect(find.text('6% off what the device reports'), findsOneWidget);
    await tapCardDone(tester);

    expect(find.text('Viewing distance'), findsOneWidget);
    final distance = h.services.runtime.deviceGeometry.defaultDistanceCm;
    expect(find.text('${distance.round()} cm'), findsOneWidget);
    await tester.tap(find.byKey(const Key('distance-ok')));
    await settle(tester);

    // Back on the features screen with the new status.
    final summary =
        tester.widget<Text>(find.byKey(const Key('calibration-summary'))).data!;
    expect(summary, contains('Red (left) and cyan (right), standard'));
    expect(summary, contains('screen size corrected'));
    expect(find.text('Redo'), findsOneWidget);

    final g = h.services.runtime.deviceGeometry;
    expect(g.source, GeometrySource.computedConfirmed);
    expect(g.confirmedByUser, isTrue);
    expect(g.pxPerCm, closeTo(160 * 1.06, 0.5));
    expect(h.services.runtime.settings.getSync('device.geometry'),
        contains('computedConfirmed'));

    final cal = h.services.features!.f1.provider!.calibration;
    expect(cal.glassesModel, 'red_cyan_standard');
    expect(cal.measuredPxPerCm, closeTo(g.pxPerCm, 1e-6));
    expect(cal.brightnessFraction, isNull);

    await h.services.runtime.ledger.flush();
    expect(h.services.runtime.ledger.allEvents().map((e) => e.type),
        contains(EventType.calibrationUpdated));
  });

  testWidgets('glasses that cannot be corrected warn but still finish',
      (tester) async {
    final h = await Harness.boot(tester);
    addTearDown(() => h.dispose(tester));
    await h.withChild();
    h.withPrescription();
    await h.pumpApp(tester);
    await openFeatures(tester);
    await tester.tap(find.byKey(const Key('calibrate')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('glasses-red_blue_paper')));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('patch-1')));
      await tester.pump();
    }
    final warning =
        tester.widget<Text>(find.byKey(const Key('calibration-warning'))).data!;
    expect(warning, contains('cannot be corrected'));
    await tester.tap(find.byKey(const Key('skip-verify')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('brightness-next')));
    await tester.pump();
    await tapCardDone(tester);
    await tester.tap(find.byKey(const Key('distance-ok')));
    await settle(tester);

    final summary =
        tester.widget<Text>(find.byKey(const Key('calibration-summary'))).data!;
    expect(summary, contains('100% crosstalk'));
    expect(summary, contains('screen size confirmed'));
    // A known profile keeps its measured numbers.
    expect(
        h.services.runtime.deviceGeometry.source, GeometrySource.knownProfile);
  });
}
