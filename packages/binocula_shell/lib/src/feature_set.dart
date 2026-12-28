/// The feature list (app-shell-plan.md, section 4): the one place that
/// knows which features exist and what each needs. Every constructor
/// argument here already exists on the feature; the shell only supplies it.
library;

import 'dart:math';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:f1_calibration/f1_calibration.dart';
import 'package:f2_parent_home/f2_parent_home.dart' hide IdSource;
import 'package:f3_fun/f3_fun.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:f6_acuity/f6_acuity.dart' hide IdSource;
import 'package:f7_content/f7_content.dart';
import 'package:f8_stereo/f8_stereo.dart';
import 'package:f9_games/f9_games.dart';

import 'bootstrap.dart';

/// The platform adapters the features need (plan, workstream E).
final class FeaturePorts {
  /// Creates the set.
  const FeaturePorts({
    required this.faceSource,
    required this.portalTransport,
    required this.catalogTransport,
    required this.downloader,
    required this.publisherKeys,
    required this.newId,
    this.reducedMotion,
    this.random,
  });

  /// F4's camera numbers.
  final FaceSource faceSource;

  /// F5's pinned HTTPS client.
  final PortalTransport portalTransport;

  /// F7's catalogue fetch.
  final CatalogTransport catalogTransport;

  /// F7's background downloads.
  final Downloader downloader;

  /// F7's pinned catalogue publisher keys (Ed25519, by key id).
  final Map<String, List<int>> publisherKeys;

  /// UUID source.
  final String Function() newId;

  /// The platform's Reduce Motion setting.
  final bool Function()? reducedMotion;

  /// Randomness for tests; null means secure.
  final Random? random;
}

/// The nine features, built and restored.
final class FeatureSet {
  FeatureSet._(this.f1, this.f2, this.f3, this.f4, this.f5, this.f6, this.f7,
      this.f8, this.f9);

  /// Builds the features for the bound child of [runtime].
  factory FeatureSet.build(AppRuntime runtime, FeaturePorts ports) {
    final child = runtime.child;
    if (child == null) throw StateError('bind a child first');
    final age = ageYears(child, runtime.config.clock.now());
    return FeatureSet._(
      F1CalibrationFeature(deviceId: runtime.deviceGeometry.deviceId),
      F2ParentHomeFeature(newId: ports.newId),
      F3FunFeature(reducedMotion: ports.reducedMotion),
      F4GazeFeature(source: ports.faceSource),
      F5ClinicianFeature(
          transport: ports.portalTransport,
          childId: child.id,
          random: ports.random),
      F6AcuityFeature(
          newId: ports.newId,
          amblyopicEye: child.amblyopicEye,
          random: ports.random),
      F7ContentFeature(
          transport: ports.catalogTransport,
          downloader: ports.downloader,
          publisherKeys: ports.publisherKeys,
          childAgeYears: age),
      F8StereoFeature(childAgeYears: age),
      F9GamesFeature(childAgeYears: age, random: ports.random),
    );
  }

  /// Calibration.
  final F1CalibrationFeature f1;

  /// Parent Home.
  final F2ParentHomeFeature f2;

  /// Fun layer.
  final F3FunFeature f3;

  /// Attention and gaze.
  final F4GazeFeature f4;

  /// Clinician sync.
  final F5ClinicianFeature f5;

  /// Home acuity check.
  final F6AcuityFeature f6;

  /// Content library.
  final F7ContentFeature f7;

  /// Stereo viewers.
  final F8StereoFeature f8;

  /// Games.
  final F9GamesFeature f9;

  /// In registration order (design section 2).
  List<Feature> get all => <Feature>[f1, f2, f3, f4, f5, f6, f7, f8, f9];

  /// Loads every feature into the Kernel, then restores the state of each
  /// one the Kernel enabled. A disabled feature has no context and is left
  /// alone.
  Future<void> loadInto(AppRuntime runtime) async {
    await runtime.loadFeatures(all);
    bool on(String id) =>
        runtime.kernel.featureById(id)?.status == FeatureStatus.enabled;
    if (on('f1_calibration')) await f1.ready();
    if (on('f2_parent_home')) await f2.restoreReminders();
    if (on('f5_clinician')) await f5.restore();
    if (on('f6_acuity')) await f6.restore();
    if (on('f7_content')) await f7.restore();
    if (on('f8_stereo')) await f8.restore();
  }
}

/// Whole years between the child's birth month and [now] (the profile
/// keeps month and year only, design 5.8).
int ageYears(ChildProfile child, DateTime now) {
  var years = now.year - child.birthYear;
  if (now.month < child.birthMonth) years -= 1;
  return years < 0 ? 0 : years;
}
