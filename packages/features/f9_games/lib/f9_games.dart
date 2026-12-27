/// Games (f9_games).
///
/// Short dichoptic mini-games that reuse the engine, with a performance-aware contrast policy, offered alongside video.
///
/// This is the Phase 0 stub: the manifest is complete and validated, and the
/// lifecycle methods are documented no-ops. The feature's own phase fills in
/// [register] and its storage; see README.md for scope and exit gate.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Entry point of the Games feature.
final class F9GamesFeature implements Feature {
  /// Creates the feature. Features are constructed by the app's composition
  /// root and must not do work in the constructor.
  F9GamesFeature();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f9_games',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Games',
        description:
            'Short dichoptic mini-games that reuse the engine, with a performance-aware contrast policy, offered alongside video.',
        extensionPoints: {
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotSessionEnd,
          ExtensionPoint.eventSubscribe,
          ExtensionPoint.stageHandle
        },
        publishes: const <EventType>{},
        subscribes: {EventType.sessionStarted, EventType.sessionEnded},
        stages: {StageId.vignette},
        capabilitiesProvided: const <Capability>{},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: false,
        childFacing: true,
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
