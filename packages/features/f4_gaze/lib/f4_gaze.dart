/// Gaze and Presence (f4_gaze).
///
/// Uses the front camera to detect presence, estimate viewing distance and track gaze, feeding attention into dose and driving the fixation blur stage.
///
/// This is the Phase 0 stub: the manifest is complete and validated, and the
/// lifecycle methods are documented no-ops. The feature's own phase fills in
/// [register] and its storage; see README.md for scope and exit gate.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Entry point of the Gaze and Presence feature.
final class F4GazeFeature implements Feature {
  /// Creates the feature. Features are constructed by the app's composition
  /// root and must not do work in the constructor.
  F4GazeFeature();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f4_gaze',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Gaze and Presence',
        description:
            'Uses the front camera to detect presence, estimate viewing distance and track gaze, feeding attention into dose and driving the fixation blur stage.',
        extensionPoints: {
          ExtensionPoint.dosePolicyHook,
          ExtensionPoint.geometryProvider,
          ExtensionPoint.stageHandle,
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.eventPublish,
          ExtensionPoint.uiFlow
        },
        publishes: {EventType.attentionSample},
        subscribes: const <EventType>{},
        stages: {StageId.fixationBlur},
        capabilitiesProvided: {
          Capability.presence,
          Capability.gaze,
          Capability.distance
        },
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: true,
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
