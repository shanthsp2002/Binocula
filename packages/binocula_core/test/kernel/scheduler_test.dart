/// The Core scheduler: quiet hours (including the wrap past midnight), the
/// per-feature daily cap, replacement by id, cancellation, namespacing
/// between features, and cancel-all on disable.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

ReminderRequest at(String id, int h, int m) => ReminderRequest(
    id: id,
    hour: h,
    minute: m,
    title: 'Therapy time',
    body: 'Ready for today?');

void main() {
  test('quiet hours wrap past midnight', () {
    const p = SchedulerPolicy();
    expect(p.isQuiet(21 * 60), isTrue);
    expect(p.isQuiet(23 * 60 + 59), isTrue);
    expect(p.isQuiet(0), isTrue);
    expect(p.isQuiet(6 * 60 + 59), isTrue);
    expect(p.isQuiet(7 * 60), isFalse);
    expect(p.isQuiet(12 * 60), isFalse);
    const day =
        SchedulerPolicy(quietStartMinute: 13 * 60, quietEndMinute: 14 * 60);
    expect(day.isQuiet(13 * 60 + 30), isTrue);
    expect(day.isQuiet(15 * 60), isFalse);
    const none = SchedulerPolicy(quietStartMinute: 60, quietEndMinute: 60);
    expect(none.isQuiet(60), isFalse);
  });

  test('refusals, cap, replacement and cancellation', () async {
    final backend = RecordingNotificationBackend();
    final core = CoreScheduler(backend);
    final f2 = core.forFeature('f2');
    expect((await f2.scheduleDaily(at('evening', 22, 0))).refusal,
        ScheduleRefusal.quietHours);
    expect((await f2.scheduleDaily(at('bad', 24, 0))).refusal,
        ScheduleRefusal.invalidRequest);
    expect((await f2.scheduleDaily(at('morning', 8, 30))).accepted, isTrue);
    expect((await f2.scheduleDaily(at('afternoon', 16, 0))).accepted, isTrue);
    expect((await f2.scheduleDaily(at('third', 17, 0))).refusal,
        ScheduleRefusal.dailyCap);
    // Replacing an existing id is not a new reminder.
    expect((await f2.scheduleDaily(at('morning', 9, 0))).accepted, isTrue);
    expect(backend.scheduled['f2:morning']!.hour, 9);
    expect(await f2.scheduled(), unorderedEquals(['morning', 'afternoon']));
    await f2.cancel('afternoon');
    await f2.cancel('nope');
    expect(backend.scheduled.keys, ['f2:morning']);
    // Another feature has its own namespace and cap.
    final f3 = core.forFeature('f3');
    expect((await f3.scheduleDaily(at('morning', 10, 0))).accepted, isTrue);
    expect(
        backend.scheduled.keys, unorderedEquals(['f2:morning', 'f3:morning']));
    await core.cancelAll('f2');
    expect(backend.scheduled.keys, ['f3:morning']);
    expect(core.remindersOf('f2'), isEmpty);
  });
}
