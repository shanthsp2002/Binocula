/// The feature: baselines, flags and events.
library;

import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f6_acuity/f6_acuity.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late FakeContext context;
  late FakeRegistry registry;
  late F6AcuityFeature f6;
  var ids = 0;

  setUp(() {
    ids = 0;
    context =
        FakeContext(MemoryStore(), FixedClock(DateTime.utc(2027, 1, 12, 16)));
    registry = FakeRegistry();
    f6 = F6AcuityFeature(
        newId: () =>
            '7a2d1d3e-0000-4000-8000-0000000${(++ids).toString().padLeft(5, '0')}',
        amblyopicEye: 'left',
        random: Random(5));
    f6.register(registry, context);
  });

  AcuityCheckConfig config() => AcuityCheckConfig(
      pxPerCm: iphone12PxPerCm(), testDistanceCm: 40, childAgeYears: 5);

  Future<AcuityOutcome> check(
      {required double fellow, required double ambly}) async {
    final c = f6.startCheck(config());
    expect(c.eyeTest.eye, Eye.right, reason: 'fellow eye first');
    expect(c.eyeToCover, Eye.left);
    runCheck(c, {
      Eye.right: SimulatedChild(fellow, Random(11), lapse: 0, slope: 0.01),
      Eye.left: SimulatedChild(ambly, Random(12), lapse: 0, slope: 0.01),
    });
    return f6.complete(c);
  }

  test('registers the capability and the subscription', () {
    expect(registry.provided[Capability.acuityCheck], same(f6));
    expect(registry.handlers.keys, [EventType.prescriptionUpdated]);
    expect(f6.fellowEye, Eye.right);
  });

  test('the first check sets home baselines and flags nothing', () async {
    expect(await f6.isDue(), isTrue);
    final o = await check(fellow: 0.0, ambly: 0.4);
    expect(o.flagged, isFalse);
    expect(o.fellowDropLines, 0);
    expect(o.amblyopicDropLines, 0);
    expect(context.published, isEmpty);
    final s = await f6.status();
    expect(s.due, isFalse);
    expect(s.rightBaseline!.source, BaselineSource.home);
    expect(s.rightBaseline!.logMar, closeTo(0.0, 0.11));
    expect(s.leftBaseline!.logMar, closeTo(0.4, 0.11));
    expect(f6.latest!.right.dropLines, 0);
    expect(f6.latest!.left.logMar, closeTo(0.4, 0.11));
  });

  test('a fellow-eye drop raises a severe report and a clinician-only pause',
      () async {
    await f6.setClinicBaseline(Eye.right, 0.0, date: '2027-01-02');
    await f6.setClinicBaseline(Eye.left, 0.4, date: '2027-01-02');
    final summaries = <AcuitySummary>[];
    f6.results.listen(summaries.add);
    final o = await check(fellow: 0.3, ambly: 0.4);
    expect(o.fellowDropLines, 3);
    expect(o.amblyopicDropLines, 0);
    expect(o.reportIds, hasLength(1));
    expect(o.pauseId, isNotNull);
    final report =
        context.published.whereType<AdverseEventReportedEvent>().single;
    expect(report.kind, 'acuityChange');
    expect(report.severity, 'severe');
    expect(report.note, contains('fellow eye 3 lines'));
    expect(validateEvent('AdverseEventReported', report.toJson()), isEmpty);
    final pause = context.published.whereType<SafetyPauseRaisedEvent>().single;
    expect(pause.raisedBy, 'system');
    expect(pause.reason, 'acuityDrop');
    expect(validateEvent('SafetyPauseRaised', pause.toJson()), isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(summaries.single.right.dropLines, 3);
    expect(summaries.single.right.baselineLogMar, 0.0);
    expect((await f6.status()).rightBaseline!.source, BaselineSource.clinic,
        reason: 'clinic baseline kept');
  });

  test('an amblyopic-eye drop is a moderate report without a pause', () async {
    await f6.setClinicBaseline(Eye.right, 0.0, date: '2027-01-02');
    await f6.setClinicBaseline(Eye.left, 0.3, date: '2027-01-02');
    final o = await check(fellow: 0.0, ambly: 0.5);
    expect(o.amblyopicDropLines, 2);
    expect(o.pauseId, isNull);
    final report =
        context.published.whereType<AdverseEventReportedEvent>().single;
    expect(report.severity, 'moderate');
    expect(context.published.whereType<SafetyPauseRaisedEvent>(), isEmpty);
    // Improvement is never flagged.
    final better = await check(fellow: 0.0, ambly: 0.1);
    expect(better.amblyopicDropLines, -2);
    expect(better.flagged, isFalse);
  });

  test(
      'a child who cannot do the test leaves baselines alone and flags nothing',
      () async {
    final c = f6.startCheck(config());
    // Fellow eye (right): miss the first symbol. Amblyopic: fine.
    final first = c.next()!;
    c.answer(SymbolSet.hotv.symbols
        .firstWhere((s) => s != first.spec.symbols.single));
    expect(c.eyeTest.eye, Eye.left);
    runCheck(
        c, {Eye.left: SimulatedChild(0.3, Random(1), lapse: 0, slope: 0.01)});
    final o = await f6.complete(c);
    expect(o.result.right.unable, isTrue);
    expect(o.fellowDropLines, isNull);
    expect(o.flagged, isFalse);
    expect((await f6.status()).rightBaseline, isNull);
    expect((await f6.status()).leftBaseline, isNotNull);
  });

  test('a new prescription makes a check due; state survives a restart',
      () async {
    await check(fellow: 0.0, ambly: 0.3);
    expect(await f6.isDue(), isFalse);
    registry.deliver(const PrescriptionUpdatedEvent(
        prescriptionId: 'x', source: 'clinician'));
    await Future<void>.delayed(Duration.zero);
    expect(await f6.isDue(), isTrue);
    final again = F6AcuityFeature(newId: () => 'y', amblyopicEye: 'left');
    again.register(FakeRegistry(), context);
    expect(again.latest, isNull);
    await again.restore();
    expect(again.latest!.date, '2027-01-12');
    expect((await again.history()).length, 1);
  });
}
