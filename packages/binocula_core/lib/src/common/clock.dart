/// Clocks for the Core.
///
/// Every timestamp the Core records comes from one of these two sources so
/// tests can control time exactly. [KitClock] (from the Kit) is the interface
/// features see; the Core adds [FakeClock] for tests and [SystemClock] for
/// the device.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Real clocks: wall time from [DateTime.now] and a monotonic millisecond
/// counter from a [Stopwatch] started when the clock was created.
///
/// The monotonic value is only comparable within one process lifetime; the
/// ledger pairs it with `seq` so ordering survives restarts.
final class SystemClock implements KitClock {
  /// Creates a clock whose monotonic counter starts now.
  SystemClock() : _stopwatch = Stopwatch()..start();

  final Stopwatch _stopwatch;

  @override
  DateTime now() => DateTime.now();

  @override
  int monotonicMs() => _stopwatch.elapsedMilliseconds;
}

/// A clock that only moves when a test tells it to.
final class FakeClock implements KitClock {
  /// Creates a fake clock starting at [wall] with monotonic time [mono].
  FakeClock({DateTime? wall, int mono = 0})
      : _wall = wall ?? DateTime.utc(2027, 1, 12, 15),
        _mono = mono;

  DateTime _wall;
  int _mono;

  @override
  DateTime now() => _wall;

  @override
  int monotonicMs() => _mono;

  /// Advances both clocks by [duration].
  void advance(Duration duration) {
    _wall = _wall.add(duration);
    _mono += duration.inMilliseconds;
  }

  /// Sets the wall clock without touching the monotonic clock, as happens
  /// when the operating system corrects the time.
  void setWall(DateTime wall) => _wall = wall;
}

/// Formats a timestamp the way every schema expects
/// (`common.schema.json#/$defs/timestamp`): ISO 8601 with milliseconds and a
/// UTC offset, e.g. `2027-01-12T16:00:00.000+01:00` or `...Z`.
String formatTimestamp(DateTime t) {
  final local = t.isUtc ? t : t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final offset = local.timeZoneOffset;
  final offsetText = t.isUtc || offset == Duration.zero
      ? 'Z'
      : '${offset.isNegative ? '-' : '+'}${two(offset.inHours.abs())}:${two(offset.inMinutes.abs() % 60)}';
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}'
      'T${two(local.hour)}:${two(local.minute)}:${two(local.second)}'
      '.${local.millisecond.toString().padLeft(3, '0')}$offsetText';
}

/// Formats a calendar date as `YYYY-MM-DD` (`common.schema.json#/$defs/date`).
String formatDate(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
