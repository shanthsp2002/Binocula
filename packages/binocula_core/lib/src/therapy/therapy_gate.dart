/// The therapy gate: whether a session may start right now, and why not
/// (design D4, requirements C6, S2, S7).
///
/// Evaluated by the Session Shell before it offers the Play button, and
/// again at start. Every reason is a stable identifier the UI maps to copy.
library;

import 'prescription.dart';
import 'safety_pauses.dart';

/// Why therapy is blocked.
enum TherapyBlock {
  /// No prescription is in force.
  noPrescription,

  /// Today lies outside the prescription's validity.
  prescriptionNotValidToday,

  /// A follow-up visit is overdue past the grace period.
  followUpOverdue,

  /// A safety pause is open.
  safetyPauseOpen,

  /// The device profile forbids therapy (too small, no valid distance).
  deviceNotAllowed,
}

/// The decision.
final class TherapyGateResult {
  /// Creates a result.
  const TherapyGateResult(this.blocks, this.openPauses);

  /// Empty when therapy may start.
  final List<TherapyBlock> blocks;

  /// The open pauses, for the UI to list.
  final List<SafetyPause> openPauses;

  /// True when nothing blocks.
  bool get allowed => blocks.isEmpty;
}

/// Decides whether therapy may start for [childId] on [today].
TherapyGateResult checkTherapyGate({
  required String childId,
  required String today,
  required Prescription? prescription,
  required SafetyPauseRegistry pauses,
  required bool deviceTherapyAllowed,
}) {
  final blocks = <TherapyBlock>[];
  if (!deviceTherapyAllowed) {
    blocks.add(TherapyBlock.deviceNotAllowed);
  }
  if (prescription == null) {
    blocks.add(TherapyBlock.noPrescription);
  } else {
    if (!prescription.isValidOn(today)) {
      blocks.add(TherapyBlock.prescriptionNotValidToday);
    }
    if (prescription.isFollowUpOverdue(today)) {
      blocks.add(TherapyBlock.followUpOverdue);
    }
  }
  final open = pauses.open(childId);
  if (open.isNotEmpty) {
    blocks.add(TherapyBlock.safetyPauseOpen);
  }
  return TherapyGateResult(blocks, open);
}
