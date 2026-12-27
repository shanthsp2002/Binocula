/// Proposes the next block length (design section 5.2, "Session plan";
/// requirement A3: short blocks).
///
/// One block lies between the prescription's `minBlockMinutes` and
/// `maxBlockMinutes` and is proposed from the minutes still owed today. The
/// parent confirms it; the child only ever sees a progress ring.
library;

import 'prescription.dart';

/// Minutes below which a remainder is not worth a block; the day counts as
/// done instead.
const int minUsefulBlockMinutes = 5;

/// Minutes to propose for the next block, or null when today's dose is done.
///
/// - Remaining = `dailyMinutes` minus attentive minutes already logged today.
/// - If remaining is at least `minBlockMinutes`, propose
///   `min(remaining, maxBlockMinutes)`.
/// - If remaining is smaller but at least [minUsefulBlockMinutes], propose the
///   remainder as a short final block.
/// - Otherwise null.
int? planBlockMinutes(
    {required Prescription prescription, required int attentiveSecondsToday}) {
  final remaining = prescription.dailyMinutes - attentiveSecondsToday ~/ 60;
  if (remaining < minUsefulBlockMinutes) return null;
  if (remaining >= prescription.minBlockMinutes) {
    return remaining < prescription.maxBlockMinutes
        ? remaining
        : prescription.maxBlockMinutes;
  }
  return remaining;
}
