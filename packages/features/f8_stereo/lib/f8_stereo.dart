/// Feature F8, Stereo Viewer Modes: the side-by-side `splitStereo`
/// display mode for phone-in-cardboard viewers, with the safety gate a
/// headset needs (design section 6, F8; requirements D1, S6).
///
/// What it does:
/// - Registers the `splitStereo` display mode with the Core and provides
///   the `splitStereoEncoder` capability. The encoder parameters put each
///   half-image under its lens (lens separation in pixels from the
///   screen's density) and carry the viewer's distortion coefficients for
///   the engine shader to pre-compensate.
/// - Keeps the chosen viewer and the child's interpupillary distance
///   (entered behind the parent gate, from the clinician or the in-app
///   measure), and gates the mode: IPD inside the viewer's range and the
///   studied range unless the clinician opts in, phone fits the viewer,
///   screen wide enough, maker's age guidance met.
/// - Tells the shell the apparent viewing distance (the lens focal
///   distance) so the Core's geometry sizes masks and blur correctly, and
///   the shorter blocks a headset calls for.
/// - Gives the alignment screen its targets.
///
/// What it does not do: render (the engine's shader does), or run without
/// the gate's say-so. Standalone headsets arrive later as separate targets.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

import 'src/gate.dart';
import 'src/layout.dart';
import 'src/viewers.dart';

export 'src/gate.dart';
export 'src/layout.dart';
export 'src/viewers.dart';

/// Storage schema version: 1 = key-value `viewerId`, `childIpdMm`,
/// `clinicianAllowsSmallIpd`.
const int f8SchemaVersion = 1;

/// Everything the shell needs to start a block in the viewer.
final class StereoSetup {
  /// Creates a setup.
  const StereoSetup({
    required this.readiness,
    required this.encoder,
    required this.effectiveDistanceCm,
    required this.alignment,
  });

  /// The gate's answer.
  final StereoReadiness readiness;

  /// Encoder object for the engine, or null when not ready.
  final Map<String, Object?>? encoder;

  /// Distance the Core geometry should use, or null when not ready.
  final double? effectiveDistanceCm;

  /// Alignment targets, or null when not ready.
  final AlignmentTargets? alignment;
}

/// The feature.
final class F8StereoFeature implements Feature, DisplayModeEncoder {
  /// Creates the feature for a child of [childAgeYears].
  F8StereoFeature({required this.childAgeYears});

  /// Child's age, for the maker's age guidance.
  final int childAgeYears;

  FeatureContext? _context;
  ViewerProfile? _viewer;
  double? _childIpdMm;
  bool _clinicianAllowsSmallIpd = false;

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f8_stereo',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Stereo Viewer',
        description:
            'Side-by-side split-stereo display mode for cardboard viewers and headsets, as an alternative to anaglyph glasses.',
        extensionPoints: {
          ExtensionPoint.displayMode,
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotParentSettings,
        },
        publishes: const <EventType>{},
        subscribes: const <EventType>{},
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.splitStereoEncoder},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: true,
        childFacing: true,
        schemaVersion: f8SchemaVersion,
      );

  /// Version 1 is key-value only; nothing to create.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _context = context;
    registry
      ..addDisplayMode(this)
      ..provide(Capability.splitStereoEncoder, this);
  }

  /// Loads the saved viewer and IPD. The app calls it once after the
  /// Kernel has loaded features.
  Future<void> restore() async {
    final store = _context!.store;
    final id = await store.get('viewerId');
    _viewer = id == null ? null : viewerById(id);
    final ipd = await store.get('childIpdMm');
    _childIpdMm = ipd == null ? null : double.tryParse(ipd);
    _clinicianAllowsSmallIpd =
        await store.get('clinicianAllowsSmallIpd') == 'true';
  }

  /// The viewer in use, or null.
  ViewerProfile? get viewer => _viewer;

  /// The child's IPD in millimetres, or null.
  double? get childIpdMm => _childIpdMm;

  /// Viewers to choose from.
  List<ViewerProfile> get viewers => builtInViewers;

  /// Chooses a viewer by id; false when unknown.
  Future<bool> setViewer(String id) async {
    final v = viewerById(id);
    if (v == null) return false;
    _viewer = v;
    await _context!.store.set('viewerId', id);
    return true;
  }

  /// Records the child's IPD (parent, behind the gate). Values outside 40
  /// to 80 mm are refused as measurement errors.
  Future<bool> setChildIpdMm(double mm) async {
    if (mm < 40 || mm > 80) return false;
    _childIpdMm = mm;
    await _context!.store.set('childIpdMm', mm.toString());
    return true;
  }

  /// The clinician's opt-in for an IPD below the studied range.
  Future<void> setClinicianAllowsSmallIpd({required bool allowed}) async {
    _clinicianAllowsSmallIpd = allowed;
    await _context!.store.set('clinicianAllowsSmallIpd', allowed.toString());
  }

  /// Runs the gate for a phone of [phoneWidthCm] whose landscape viewport
  /// is [request].
  StereoReadiness check(EncoderRequest request,
          {required double phoneWidthCm}) =>
      checkStereoGate(
        viewer: _viewer,
        childIpdMm: _childIpdMm,
        childAgeYears: childAgeYears,
        clinicianAllowsSmallIpd: _clinicianAllowsSmallIpd,
        phoneWidthCm: phoneWidthCm,
        halfScreenWidthCm: request.viewportWidthPx / request.pxPerCm / 2,
      );

  /// The gate plus, when ready, everything the shell needs.
  StereoSetup setup(EncoderRequest request, {required double phoneWidthCm}) {
    final r = check(request, phoneWidthCm: phoneWidthCm);
    if (!r.ready) {
      return StereoSetup(
          readiness: r,
          encoder: null,
          effectiveDistanceCm: null,
          alignment: null);
    }
    final ipdPx = ipdPxFor(_viewer!.lensSeparationMm, request.pxPerCm);
    return StereoSetup(
      readiness: r,
      encoder: encoderParams(request),
      effectiveDistanceCm: _viewer!.effectiveDistanceCm,
      alignment: alignmentTargets(request, ipdPx),
    );
  }

  /// Settings view as JSON.
  Future<Map<String, Object?>> status() async => <String, Object?>{
        'viewer': _viewer?.toJson(),
        'childIpdMm': _childIpdMm,
        'clinicianAllowsSmallIpd': _clinicianAllowsSmallIpd,
        'minStudiedIpdMm': minStudiedIpdMm,
        'rules': {
          'maxContinuousMinutes': maxContinuousMinutesInViewer,
          'breakMinutes': breakMinutesInViewer,
        },
      };

  // DisplayModeEncoder.

  @override
  String get mode => 'splitStereo';

  /// Throws [StateError] unless a viewer is chosen; the Core then serves
  /// no encoder and the shell falls back to anaglyph. The gate's other
  /// checks are the shell's to run through [setup] before a session.
  @override
  Map<String, Object?> encoderParams(EncoderRequest request) {
    final v = _viewer;
    if (v == null) throw StateError('no viewer chosen');
    return splitStereoEncoderJson(
      ipdPx: ipdPxFor(v.lensSeparationMm, request.pxPerCm),
      lensDistortion: v.lensDistortion,
    );
  }

  /// Debug view of a layout for [request].
  String describeLayout(EncoderRequest request) {
    final v = _viewer;
    if (v == null) return 'no viewer';
    final l = splitStereoLayout(
        widthPx: request.viewportWidthPx,
        heightPx: request.viewportHeightPx,
        ipdPx: ipdPxFor(v.lensSeparationMm, request.pxPerCm),
        amblyopicEye: request.amblyopicEye);
    return jsonEncode({'left': l.left.toJson(), 'right': l.right.toJson()});
  }

  @override
  Future<void> dispose() async {}
}
