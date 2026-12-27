/// Daily reminder settings (requirement A5) on top of the Core scheduler,
/// which enforces quiet hours and the cap. The feature stores the family's
/// chosen time so it can re-request it after a reinstall or when the Core
/// policy changes.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// Reminder id this feature uses.
const String dailyReminderId = 'daily';

/// The family's chosen reminder time.
final class ReminderSettings {
  /// Creates settings.
  const ReminderSettings(
      {required this.enabled, required this.hour, required this.minute});

  /// Parses the stored form.
  factory ReminderSettings.fromJson(Map<String, Object?> j) => ReminderSettings(
      enabled: j['enabled']! as bool,
      hour: j['hour']! as int,
      minute: j['minute']! as int);

  /// Default: off, 17:00.
  static const ReminderSettings off =
      ReminderSettings(enabled: false, hour: 17, minute: 0);

  /// Whether a reminder is wanted.
  final bool enabled;

  /// Local hour.
  final int hour;

  /// Local minute.
  final int minute;

  /// Stored form.
  Map<String, Object?> toJson() =>
      <String, Object?>{'enabled': enabled, 'hour': hour, 'minute': minute};
}

/// Reads, writes and applies reminder settings.
final class Reminders {
  /// Creates the helper. [title] and [body] are the notification copy; the
  /// app passes localised strings.
  const Reminders(this.store, this.scheduler,
      {this.title = 'Binocula time',
      this.body = 'A few minutes of cartoon therapy today?'});

  /// Feature storage.
  final FeatureStore store;

  /// The Core scheduler view for this feature.
  final KitScheduler scheduler;

  /// Notification title.
  final String title;

  /// Notification body.
  final String body;

  static const String _key = 'reminder';

  /// Current settings.
  Future<ReminderSettings> load() async {
    final raw = await store.get(_key);
    return raw == null
        ? ReminderSettings.off
        : ReminderSettings.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  /// Saves [s] and asks the Core to schedule or cancel accordingly. Returns
  /// the Core's answer; when refused, the settings are stored as disabled so
  /// the card shows the refusal reason rather than a reminder that will not
  /// fire.
  Future<ScheduleResult> apply(ReminderSettings s) async {
    if (!s.enabled) {
      await scheduler.cancel(dailyReminderId);
      await store.set(_key, jsonEncode(s.toJson()));
      return const ScheduleResult.accepted();
    }
    final result = await scheduler.scheduleDaily(ReminderRequest(
        id: dailyReminderId,
        hour: s.hour,
        minute: s.minute,
        title: title,
        body: body));
    await store.set(
        _key,
        jsonEncode((result.accepted
                ? s
                : ReminderSettings(
                    enabled: false, hour: s.hour, minute: s.minute))
            .toJson()));
    return result;
  }

  /// Re-requests the stored reminder (on each launch, since the platform may
  /// have dropped it).
  Future<void> restore() async {
    final s = await load();
    if (s.enabled) await apply(s);
  }
}
