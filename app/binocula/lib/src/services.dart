/// What every screen reaches for: the booted runtime, the features, the
/// day planner and the session coordinator, plus the few operations that
/// combine them (creating the child, saving a prescription, importing a
/// show). Screens call these and render; the rules stay in the shell.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:f1_calibration/f1_calibration.dart'
    show CalibrationFlow, F1CalibrationFeature;

import 'adapters.dart' show PickedVideo;

/// Picks a video for import, or null when the parent cancels.
typedef VideoPicker = Future<PickedVideo?> Function();

/// The app's services over a booted runtime.
final class AppServices {
  /// Creates the services. [features] is given when a child was already
  /// bound at boot; otherwise it is built by [createChild].
  AppServices({
    required this.runtime,
    required EngineFactory engineFactory,
    required this.ports,
    required this.newId,
    required this.pickVideo,
    FeatureSet? features,
  })  : _features = features,
        planner = DayPlanner(runtime),
        coordinator = SessionCoordinator(runtime,
            engineFactory: engineFactory, newId: newId);

  /// The booted Core.
  final AppRuntime runtime;

  /// Ports the features are built over.
  final FeaturePorts ports;

  /// Fresh ids.
  final String Function() newId;

  /// The file picker.
  final VideoPicker pickVideo;

  /// Plans the day.
  final DayPlanner planner;

  /// Runs blocks.
  final SessionCoordinator coordinator;

  FeatureSet? _features;

  /// The features, once a child exists.
  FeatureSet? get features => _features;

  /// The bound child, or null before setup.
  ChildProfile? get child => runtime.child;

  /// The child's age in whole years, or null before setup.
  int? get childAgeYears {
    final c = child;
    return c == null ? null : ageYears(c, runtime.config.clock.now());
  }

  /// Today in the Core's date form.
  String today() => runtime.today();

  /// Whether the feature [id] is loaded and enabled.
  bool featureOn(String id) =>
      runtime.kernel.featureById(id)?.status == FeatureStatus.enabled;

  /// First-run completion: binds [child] and loads the features for it.
  Future<void> createChild(ChildProfile child) async {
    runtime.bindChild(child);
    _features = FeatureSet.build(runtime, ports);
    await _features!.loadInto(runtime);
  }

  /// Plans today.
  Future<DayPlan> planToday() => planner.plan();

  /// Stores [rx] as the prescription in force and tells the Core.
  void savePrescription(Prescription rx) {
    final provider = runtime.prescriptionProvider;
    if (provider == null) throw StateError('no child bound');
    provider.save(rx);
  }

  /// The prescription in force today, or null.
  Prescription? currentPrescription() {
    final c = child;
    return c == null
        ? null
        : runtime.prescriptions.currentFor(c.id, runtime.today());
  }

  /// Picks a video and adds it to the local library for the child's age
  /// band. Returns null when the parent cancelled.
  Future<ContentItem?> importVideo() async {
    final picked = await pickVideo();
    if (picked == null) return null;
    return runtime.localContent.import(
        id: newId(),
        title: picked.title,
        durationMs: picked.durationMs,
        ageBand: ageBandFor(childAgeYears ?? 7),
        path: picked.path);
  }

  /// Everything in the catalogue.
  Future<List<ContentItem>> allContent() => runtime.kernel.content.list();

  /// Blocks the parent must clear and other words for the parent screen.
  Future<StartState> startState() async =>
      StartState.fromPlan(await planToday());

  /// F1 when it is loaded and enabled, else null.
  F1CalibrationFeature? get _f1 {
    final f = _features?.f1;
    return f != null && featureOn('f1_calibration') ? f : null;
  }

  /// What the settings card says about this device's calibration, or null
  /// when F1 is off.
  CalibrationStatus? calibrationStatus() {
    final cal = _f1?.provider?.calibration;
    return cal == null ? null : CalibrationStatus(cal);
  }

  /// Starts F1's wizard with this device's geometry. Throws [StateError]
  /// when F1 is off.
  CalibrationFlow startCalibration() {
    final f1 = _f1;
    if (f1 == null) throw StateError('calibration is not enabled');
    final i = calibrationInputsFor(runtime.deviceGeometry);
    return f1.startCalibration(
        platformPxPerCm: i.platformPxPerCm,
        defaultBrightnessFraction: i.defaultBrightnessFraction,
        targetDistanceCm: i.targetDistanceCm);
  }

  /// Stores a finished wizard through F1 (record, capability, event) and,
  /// when the screen check changes what the Core knows about this device,
  /// confirms the new geometry.
  Future<DisplayCalibration> completeCalibration(CalibrationFlow flow) async {
    final f1 = _f1;
    if (f1 == null) throw StateError('calibration is not enabled');
    final result = await f1.complete(flow);
    final geometry = geometryAfterCalibration(runtime, flow.screenCheck!);
    if (geometry != null) runtime.confirmGeometry(geometry);
    return result;
  }
}

/// The catalogue age band a child of [ageYears] belongs to.
AgeBand ageBandFor(int ageYears) => ageYears < 5
    ? AgeBand.years3to5
    : ageYears < 7
        ? AgeBand.years5to7
        : AgeBand.years7to12;
