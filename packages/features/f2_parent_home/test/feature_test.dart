/// The feature through the Kit interfaces with test doubles: registration,
/// adherence from delivered events, symptom reports and the pauses they
/// raise (schema-valid payloads), clearing, reminders through the
/// scheduler including refusal, and prescription acknowledgement.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f2_parent_home/f2_parent_home.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late MemoryStore store;
  late FakeRegistry registry;
  late FakeContext context;
  late F2ParentHomeFeature f2;
  var ids = 0;

  setUp(() async {
    store = MemoryStore();
    registry = FakeRegistry();
    context = FakeContext(store, FixedClock(DateTime.utc(2027, 1, 20, 17)));
    context.prescriptions.summary = localRx();
    ids = 0;
    f2 = F2ParentHomeFeature(
        newId: () =>
            '7a2d1d3e-0000-4000-8000-0000000000${(++ids).toString().padLeft(2, '0')}');
    await f2.migrate(null, store);
    f2.register(registry, context);
  });

  test('registers as safetyPauseSource and subscribes to the four events', () {
    expect(registry.provided[Capability.safetyPauseSource], same(f2));
    expect(
        (registry.provided[Capability.safetyPauseSource]! as SafetyPauseSource)
            .sourceName,
        'Parent Home');
    expect(
        registry.handlers.keys,
        containsAll([
          EventType.sessionEnded,
          EventType.safetyPauseRaised,
          EventType.safetyPauseCleared,
          EventType.prescriptionUpdated
        ]));
    expect(f2.prescription!.dailyMinutes, 60);
  });

  test('delivered SessionEnded events feed the dashboard', () async {
    registry.deliver(Delivered(
        EventType.sessionEnded,
        {
          'endReason': 'completed',
          'elapsedSeconds': 1800,
          'attentiveSeconds': 1500,
          'pausedSeconds': 60,
          'pauseCount': 1
        },
        seq: 5,
        tsWall: '2027-01-20T16:00:00.000Z'));
    await Future<void>.delayed(Duration.zero);
    final s = await f2.dashboard('2027-01-20');
    expect(s.todayMinutes, 25);
    expect(s.weekMinutes, 25);
    expect((await f2.adherence.totalsFor('2027-01-20')).pausedSeconds, 60);
  });

  test(
      'a headache report raises a pause; eye strain does not; severe always does',
      () async {
    final pauseId = await f2.reportSymptom(
        kind: 'headache',
        severity: 'mild',
        duringSession: true,
        note: 'after 10 minutes');
    expect(pauseId, isNotNull);
    expect(context.published.map((e) => e.type),
        [EventType.adverseEventReported, EventType.safetyPauseRaised]);
    final report = context.published[0].toJson();
    final raised = context.published[1].toJson();
    expect(validateEvent('AdverseEventReported', report), isEmpty);
    expect(validateEvent('SafetyPauseRaised', raised), isEmpty);
    expect(report['kind'], 'headache');
    expect(report['reportedBy'], 'parent');
    expect(raised['reason'], 'headache');
    expect(raised['raisedBy'], 'parent');
    expect(raised['pauseId'], pauseId);
    expect((await f2.pauses.open()).single.reportId, report['reportId']);
    expect((await f2.dashboard('2027-01-20')).openPauseCount, 1);

    expect(await f2.reportSymptom(kind: 'eyeStrain', severity: 'moderate'),
        isNull);
    expect(context.published.length, 3);
    final severe = await f2.reportSymptom(kind: 'nausea', severity: 'severe');
    expect(severe, isNotNull);
    expect(context.published.last.toJson()['reason'], 'other');
    final acuity =
        await f2.reportSymptom(kind: 'acuityChange', severity: 'severe');
    expect(acuity, isNotNull);
    expect(context.published.last.toJson()['reason'], 'acuityDrop');
    expect((await f2.pauses.open()).length, 3);
    expect(
        context.logger.lines
            .where((l) => l.contains('safety pause raised'))
            .length,
        3);
    expect(() => f2.reportSymptom(kind: 'sneeze', severity: 'mild'),
        throwsArgumentError);
    expect(() => f2.reportSymptom(kind: 'other', severity: 'huge'),
        throwsArgumentError);
  });

  test(
      'clearing publishes SafetyPauseCleared and marks the pause closed; a Core clear is mirrored',
      () async {
    final pauseId =
        (await f2.reportSymptom(kind: 'doubleVision', severity: 'moderate'))!;
    expect(await f2.clearPause(pauseId, note: 'gone by morning'), isTrue);
    final cleared = context.published.last.toJson();
    expect(validateEvent('SafetyPauseCleared', cleared), isEmpty);
    expect(cleared['clearedBy'], 'parent');
    expect((await f2.pauses.byId(pauseId))!.isOpen, isFalse);
    expect(await f2.clearPause(pauseId), isFalse);
    expect(await f2.clearPause('unknown'), isFalse);
    // A clinician clears another pause through the Core: the bus tells us.
    final second =
        (await f2.reportSymptom(kind: 'newEyeTurn', severity: 'mild'))!;
    registry.deliver(Delivered(EventType.safetyPauseCleared,
        {'pauseId': second, 'clearedBy': 'clinician'},
        seq: 9, tsWall: '2027-01-21T09:00:00.000Z', source: 'f5_clinician'));
    await Future<void>.delayed(Duration.zero);
    expect(
        (await f2.pauses.byId(second))!.clearedAt, '2027-01-21T09:00:00.000Z');
    expect(await f2.pauses.open(), isEmpty);
  });

  test('reminders go through the scheduler and remember refusals', () async {
    expect((await f2.reminders.load()).enabled, isFalse);
    final ok = await f2.reminders
        .apply(const ReminderSettings(enabled: true, hour: 17, minute: 30));
    expect(ok.accepted, isTrue);
    expect(context.fakeScheduler.reminders[dailyReminderId]!.minute, 30);
    expect((await f2.reminders.load()).enabled, isTrue);
    context.fakeScheduler.refuseWith = ScheduleRefusal.quietHours;
    final refused = await f2.reminders
        .apply(const ReminderSettings(enabled: true, hour: 22, minute: 0));
    expect(refused.refusal, ScheduleRefusal.quietHours);
    final stored = await f2.reminders.load();
    expect(stored.enabled, isFalse);
    expect(stored.hour, 22);
    context.fakeScheduler.refuseWith = null;
    await f2.reminders
        .apply(const ReminderSettings(enabled: true, hour: 8, minute: 0));
    context.fakeScheduler.reminders.clear();
    await f2.restoreReminders();
    expect(context.fakeScheduler.reminders[dailyReminderId]!.hour, 8);
    await f2.reminders.apply(ReminderSettings.off);
    expect(context.fakeScheduler.reminders, isEmpty);
  });

  test('acknowledging the prescription reaches the provider', () async {
    await f2.acknowledgePrescription();
    expect(context.prescriptions.acknowledged, [localRx().id]);
    context.prescriptions.summary = null;
    await f2.acknowledgePrescription();
    expect(context.prescriptions.acknowledged.length, 1);
    expect((await f2.dashboard('2027-01-20')).weeklyTargetMinutes, 0);
  });
}
