/// The Core scheduler (design section 5.9): the one place features can
/// request notifications, with quiet hours and a daily cap enforced here so
/// no feature can nag a family.
///
/// Pure Dart. The platform side (`flutter_local_notifications`,
/// `workmanager`) sits behind [NotificationBackend], which the app
/// implements; tests use [RecordingNotificationBackend]. Each feature gets
/// its own [KitScheduler] view through [CoreScheduler.forFeature], whose
/// reminder ids are namespaced by feature so two features cannot collide.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// What the Core asks the platform to do.
abstract interface class NotificationBackend {
  /// Schedules (or replaces) a daily notification. [key] is globally unique.
  Future<void> scheduleDaily(
      String key, int hour, int minute, String title, String body);

  /// Cancels [key]; no error if absent.
  Future<void> cancel(String key);
}

/// A backend that remembers requests; for tests and for platforms without
/// notification support.
final class RecordingNotificationBackend implements NotificationBackend {
  /// Scheduled notifications by key.
  final Map<String, ReminderRequest> scheduled = <String, ReminderRequest>{};

  @override
  Future<void> scheduleDaily(
      String key, int hour, int minute, String title, String body) async {
    scheduled[key] = ReminderRequest(
        id: key, hour: hour, minute: minute, title: title, body: body);
  }

  @override
  Future<void> cancel(String key) async => scheduled.remove(key);
}

/// Family-wide notification policy.
final class SchedulerPolicy {
  /// Creates a policy. Quiet hours are a half-open window of minutes since
  /// midnight that may wrap past midnight; the default is 21:00 to 07:00.
  const SchedulerPolicy({
    this.quietStartMinute = 21 * 60,
    this.quietEndMinute = 7 * 60,
    this.dailyCapPerFeature = 2,
  });

  /// Start of quiet hours, minutes since local midnight.
  final int quietStartMinute;

  /// End of quiet hours (exclusive), minutes since local midnight.
  final int quietEndMinute;

  /// Most daily reminders one feature may hold.
  final int dailyCapPerFeature;

  /// True if [minuteOfDay] lies inside quiet hours.
  bool isQuiet(int minuteOfDay) {
    if (quietStartMinute == quietEndMinute) {
      return false;
    }
    if (quietStartMinute < quietEndMinute) {
      return minuteOfDay >= quietStartMinute && minuteOfDay < quietEndMinute;
    }
    return minuteOfDay >= quietStartMinute || minuteOfDay < quietEndMinute;
  }
}

/// The scheduler.
final class CoreScheduler {
  /// Creates a scheduler over [backend] with [policy].
  CoreScheduler(this.backend, {this.policy = const SchedulerPolicy()});

  /// The platform side.
  final NotificationBackend backend;

  /// Quiet hours and caps.
  SchedulerPolicy policy;

  final Map<String, Map<String, ReminderRequest>> _byFeature =
      <String, Map<String, ReminderRequest>>{};

  /// The view handed to feature [featureId].
  KitScheduler forFeature(String featureId) =>
      _FeatureScheduler(this, featureId);

  /// Every reminder held by [featureId].
  Map<String, ReminderRequest> remindersOf(String featureId) =>
      Map.unmodifiable(
          _byFeature[featureId] ?? const <String, ReminderRequest>{});

  /// Cancels everything a feature scheduled (on disable).
  Future<void> cancelAll(String featureId) async {
    final mine = _byFeature.remove(featureId);
    if (mine == null) {
      return;
    }
    for (final id in mine.keys) {
      await backend.cancel(_key(featureId, id));
    }
  }

  static String _key(String featureId, String id) => '$featureId:$id';

  Future<ScheduleResult> _schedule(String featureId, ReminderRequest r) async {
    if (!r.isValid) {
      return const ScheduleResult.refused(ScheduleRefusal.invalidRequest);
    }
    if (policy.isQuiet(r.minuteOfDay)) {
      return const ScheduleResult.refused(ScheduleRefusal.quietHours);
    }
    final mine =
        _byFeature.putIfAbsent(featureId, () => <String, ReminderRequest>{});
    if (!mine.containsKey(r.id) && mine.length >= policy.dailyCapPerFeature) {
      return const ScheduleResult.refused(ScheduleRefusal.dailyCap);
    }
    mine[r.id] = r;
    await backend.scheduleDaily(
        _key(featureId, r.id), r.hour, r.minute, r.title, r.body);
    return const ScheduleResult.accepted();
  }

  Future<void> _cancel(String featureId, String id) async {
    if (_byFeature[featureId]?.remove(id) != null) {
      await backend.cancel(_key(featureId, id));
    }
  }
}

final class _FeatureScheduler implements KitScheduler {
  _FeatureScheduler(this.core, this.featureId);
  final CoreScheduler core;
  final String featureId;

  @override
  Future<ScheduleResult> scheduleDaily(ReminderRequest request) =>
      core._schedule(featureId, request);

  @override
  Future<void> cancel(String id) => core._cancel(featureId, id);

  @override
  Future<List<String>> scheduled() async =>
      core.remindersOf(featureId).keys.toList();
}
