/// Calibration (f1_calibration).
///
/// Guides the parent through glasses, anaglyph crosstalk and physical screen-size calibration so therapy geometry and colour separation are correct on this device.
///
/// This is the Phase 0 stub: the manifest is complete and validated, and the
/// lifecycle methods are documented no-ops. The feature's own phase fills in
/// [register] and its storage; see README.md for scope and exit gate.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Entry point of the Calibration feature.
final class F1CalibrationFeature implements Feature {
  /// Creates the feature. Features are constructed by the app's composition
  /// root and must not do work in the constructor.
  F1CalibrationFeature();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f1_calibration',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Calibration',
        description:
            'Guides the parent through glasses, anaglyph crosstalk and physical screen-size calibration so therapy geometry and colour separation are correct on this device.',
        extensionPoints: {
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.eventPublish
        },
        publishes: {EventType.calibrationUpdated},
        subscribes: const <EventType>{},
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.calibrationMatrix},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: false,
        childFacing: false,
        schemaVersion: 0,
      );

  @override
  Future<void> migrate(int? from, FeatureStore store) async {
    // Phase 0: no storage yet. Each later schema version adds its migration
    // here, guarded by `from`, and must stay idempotent.
  }

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    // Phase 0: nothing attached. Only extension points declared in the
    // manifest may be used here; the Kernel enforces it.
  }

  @override
  Future<void> dispose() async {
    // Phase 0: nothing to release.
  }
}
