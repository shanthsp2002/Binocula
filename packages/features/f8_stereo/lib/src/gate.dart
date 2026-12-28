/// The headset safety gate (requirements D1, S6): before split-stereo
/// therapy runs, the child's interpupillary distance must sit inside the
/// viewer's range and inside the range the evidence covers, the phone must
/// fit the viewer, the screen must hold two half-images at the lens
/// spacing, and the maker's age guidance must be met. Breaks are
/// enforced through shorter blocks.
library;

import 'viewers.dart';

/// Smallest IPD the headset trials studied (Luminopia was not studied
/// below this), in millimetres. Below it the clinician must opt in.
const double minStudiedIpdMm = 52;

/// How far the lenses may sit from the child's eyes before the parent is
/// told to adjust or change the viewer.
const double lensMismatchWarnMm = 4;

/// Longest continuous block in a headset before a break (S6).
const int maxContinuousMinutesInViewer = 15;

/// Break between headset blocks.
const int breakMinutesInViewer = 5;

/// Why the mode is blocked.
enum StereoBlock {
  /// No viewer chosen.
  noViewer,

  /// The child's IPD has not been entered.
  noIpd,

  /// IPD below the viewer's range.
  ipdBelowViewer,

  /// IPD above the viewer's range.
  ipdAboveViewer,

  /// IPD below the studied range and no clinician opt-in.
  ipdBelowEvidence,

  /// The phone does not fit the viewer.
  phoneDoesNotFit,

  /// Each half of the screen is narrower than a lens needs.
  screenTooNarrow,

  /// Younger than the maker allows.
  belowVendorAge,
}

/// Things to tell the parent that do not block.
enum StereoWarning {
  /// Fixed lenses more than [lensMismatchWarnMm] from the child's IPD.
  lensMismatch,

  /// The maker's age guidance has not been entered for this viewer.
  vendorAgeUnknown,

  /// IPD below the studied range, allowed by the clinician.
  ipdBelowEvidenceAllowed,
}

/// Block rules in a viewer.
final class StereoSessionRules {
  /// Creates rules.
  const StereoSessionRules(
      {required this.maxContinuousMinutes, required this.breakMinutes});

  /// Cap on one block.
  final int maxContinuousMinutes;

  /// Rest between blocks.
  final int breakMinutes;
}

/// The gate's answer.
final class StereoReadiness {
  /// Creates a readiness report.
  const StereoReadiness({
    required this.blocks,
    required this.warnings,
    required this.viewer,
    required this.rules,
  });

  /// What blocks the mode; empty when ready.
  final List<StereoBlock> blocks;

  /// Advice for the parent.
  final List<StereoWarning> warnings;

  /// The viewer in use, or null.
  final ViewerProfile? viewer;

  /// Block rules when ready.
  final StereoSessionRules rules;

  /// True when therapy may run in the viewer.
  bool get ready => blocks.isEmpty;
}

/// Checks the gate.
StereoReadiness checkStereoGate({
  required ViewerProfile? viewer,
  required double? childIpdMm,
  required int childAgeYears,
  required bool clinicianAllowsSmallIpd,
  required double phoneWidthCm,
  required double halfScreenWidthCm,
}) {
  final blocks = <StereoBlock>[];
  final warnings = <StereoWarning>[];
  const rules = StereoSessionRules(
      maxContinuousMinutes: maxContinuousMinutesInViewer,
      breakMinutes: breakMinutesInViewer);
  if (viewer == null) {
    return StereoReadiness(
        blocks: [StereoBlock.noViewer],
        warnings: warnings,
        viewer: null,
        rules: rules);
  }
  if (childIpdMm == null) {
    blocks.add(StereoBlock.noIpd);
  } else {
    if (childIpdMm < viewer.ipdRangeMm[0]) {
      blocks.add(StereoBlock.ipdBelowViewer);
    }
    if (childIpdMm > viewer.ipdRangeMm[1]) {
      blocks.add(StereoBlock.ipdAboveViewer);
    }
    if (childIpdMm < minStudiedIpdMm) {
      if (clinicianAllowsSmallIpd) {
        warnings.add(StereoWarning.ipdBelowEvidenceAllowed);
      } else {
        blocks.add(StereoBlock.ipdBelowEvidence);
      }
    }
    if (!viewer.adjustableLenses &&
        (childIpdMm - viewer.lensSeparationMm).abs() > lensMismatchWarnMm) {
      warnings.add(StereoWarning.lensMismatch);
    }
  }
  if (phoneWidthCm < viewer.phoneWidthRangeCm[0] ||
      phoneWidthCm > viewer.phoneWidthRangeCm[1]) {
    blocks.add(StereoBlock.phoneDoesNotFit);
  }
  // Each half-image is centred under its lens, lensSeparation/2 from the
  // screen's middle; the half must reach at least that far.
  if (halfScreenWidthCm * 10 < viewer.lensSeparationMm / 2) {
    blocks.add(StereoBlock.screenTooNarrow);
  }
  final minAge = viewer.vendorMinAgeYears;
  if (minAge == null) {
    warnings.add(StereoWarning.vendorAgeUnknown);
  } else if (childAgeYears < minAge) {
    blocks.add(StereoBlock.belowVendorAge);
  }
  return StereoReadiness(
      blocks: blocks, warnings: warnings, viewer: viewer, rules: rules);
}
