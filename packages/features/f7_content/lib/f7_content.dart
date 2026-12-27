/// Content Library (f7_content).
///
/// Licensed and curated children's video with age filters, downloads for offline play and parental selection.
///
/// This is the Phase 0 stub: the manifest is complete and validated, and the
/// lifecycle methods are documented no-ops. The feature's own phase fills in
/// [register] and its storage; see README.md for scope and exit gate.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Entry point of the Content Library feature.
final class F7ContentFeature implements Feature {
  /// Creates the feature. Features are constructed by the app's composition
  /// root and must not do work in the constructor.
  F7ContentFeature();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f7_content',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Content Library',
        description:
            'Licensed and curated children\'s video with age filters, downloads for offline play and parental selection.',
        extensionPoints: {
          ExtensionPoint.contentProvider,
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.capabilityProvider
        },
        publishes: const <EventType>{},
        subscribes: const <EventType>{},
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.contentLibrary},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: true,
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
