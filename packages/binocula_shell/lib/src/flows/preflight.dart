/// The parent's pre-flight checklist before a block (design 5.10): glasses
/// on, the viewing distance for this device, brightness at the profile's
/// target, landscape. One tap each, no reading required by the child.
library;

import 'package:binocula_core/binocula_core.dart';

/// One checklist item.
enum PreflightStep {
  /// The child's therapy glasses (red and cyan, or the viewer) are on.
  glassesOn,

  /// The device is propped at the viewing distance.
  distance,

  /// Screen brightness is at the calibrated target.
  brightness,

  /// The device is in landscape.
  landscape,
}

/// The checklist with the numbers its illustrations need.
final class Preflight {
  Preflight._(
      {required this.steps,
      required this.distanceCm,
      required this.brightnessFraction,
      required this.inViewer});

  /// Builds the checklist for [geometry]. In a viewer (F8) the distance
  /// step shows the viewer's fixed distance instead of a propping
  /// illustration, and the landscape step stays (viewers are landscape).
  factory Preflight.forDevice(DeviceGeometry geometry,
      {double? inViewerDistanceCm}) {
    return Preflight._(
        steps: PreflightStep.values,
        distanceCm: inViewerDistanceCm ?? geometry.defaultDistanceCm,
        brightnessFraction: geometry.brightnessTargetFraction,
        inViewer: inViewerDistanceCm != null);
  }

  /// Steps in order.
  final List<PreflightStep> steps;

  /// Distance the illustration shows, centimetres.
  final double distanceCm;

  /// Brightness the device should be set to as a fraction of maximum, or
  /// null when the profile has no peak-brightness figure (then the step
  /// asks for a comfortable mid level).
  final double? brightnessFraction;

  /// Whether the block runs in a stereo viewer.
  final bool inViewer;

  final Set<PreflightStep> _done = <PreflightStep>{};

  /// Steps checked so far.
  Set<PreflightStep> get done => Set<PreflightStep>.unmodifiable(_done);

  /// Whether [step] is checked.
  bool isDone(PreflightStep step) => _done.contains(step);

  /// Toggles [step].
  void toggle(PreflightStep step) {
    if (!_done.remove(step)) _done.add(step);
  }

  /// Marks [step] done.
  void check(PreflightStep step) => _done.add(step);

  /// All steps checked.
  bool get complete => _done.length == steps.length;

  /// The first unchecked step, or null.
  PreflightStep? get next => steps
      .cast<PreflightStep?>()
      .firstWhere((s) => !_done.contains(s), orElse: () => null);
}
