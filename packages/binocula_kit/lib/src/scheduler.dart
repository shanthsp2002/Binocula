/// The scheduler a feature reaches through `context.scheduler`
/// (KIT-1.0.md section 4, extension point `scheduler`).
///
/// Features ask for daily reminders by local time; the Core decides. It
/// refuses times inside the family's quiet hours and more reminders than the
/// daily cap, so no feature can nag. The Core forwards accepted requests to
/// the platform notification plugin; nothing here touches a platform.
library;

/// Why a request was refused.
enum ScheduleRefusal {
  /// The time falls inside quiet hours.
  quietHours,

  /// The feature already has as many daily reminders as the cap allows.
  dailyCap,

  /// Hour or minute out of range, or an empty title.
  invalidRequest,
}

/// A daily reminder at a local time.
final class ReminderRequest {
  /// Creates a request. [id] is unique within the feature; scheduling the
  /// same id again replaces the earlier reminder.
  const ReminderRequest({
    required this.id,
    required this.hour,
    required this.minute,
    required this.title,
    required this.body,
  });

  /// Feature-local identifier.
  final String id;

  /// Local hour, 0 to 23.
  final int hour;

  /// Local minute, 0 to 59.
  final int minute;

  /// Notification title.
  final String title;

  /// Notification body.
  final String body;

  /// Minutes since local midnight.
  int get minuteOfDay => hour * 60 + minute;

  /// True if hour, minute and title are usable.
  bool get isValid =>
      hour >= 0 && hour < 24 && minute >= 0 && minute < 60 && title.isNotEmpty;
}

/// Outcome of a schedule request.
final class ScheduleResult {
  /// Creates a result.
  const ScheduleResult.accepted() : refusal = null;

  /// Creates a refusal.
  const ScheduleResult.refused(ScheduleRefusal this.refusal);

  /// Null when accepted.
  final ScheduleRefusal? refusal;

  /// True when the reminder was scheduled.
  bool get accepted => refusal == null;
}

/// Notifications and background slots within Core caps.
abstract interface class KitScheduler {
  /// Schedules (or replaces) a daily reminder.
  Future<ScheduleResult> scheduleDaily(ReminderRequest request);

  /// Cancels the reminder with [id]; no error if none.
  Future<void> cancel(String id);

  /// Ids of this feature's scheduled reminders.
  Future<List<String>> scheduled();
}
