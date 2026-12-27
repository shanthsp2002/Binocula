/// Parent Home (f2_parent_home).
///
/// The parent's dashboard: adherence at a glance, prescription behind the gate, adverse-event reporting, safety pauses and reminders.
///
/// This is the Phase 0 stub: the manifest is complete and validated, and the
/// lifecycle methods are documented no-ops. The feature's own phase fills in
/// [register] and its storage; see README.md for scope and exit gate.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Entry point of the Parent Home feature.
final class F2ParentHomeFeature implements Feature {
  /// Creates the feature. Features are constructed by the app's composition
  /// root and must not do work in the constructor.
  F2ParentHomeFeature();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f2_parent_home',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Parent Home',
        description:
            'The parent\'s dashboard: adherence at a glance, prescription behind the gate, adverse-event reporting, safety pauses and reminders.',
        extensionPoints: {
          ExtensionPoint.uiSlotHome,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.uiFlow,
          ExtensionPoint.eventSubscribe,
          ExtensionPoint.eventPublish,
          ExtensionPoint.scheduler,
          ExtensionPoint.capabilityProvider
        },
        publishes: {
          EventType.adverseEventReported,
          EventType.safetyPauseRaised,
          EventType.safetyPauseCleared
        },
        subscribes: {
          EventType.sessionEnded,
          EventType.safetyPauseRaised,
          EventType.safetyPauseCleared,
          EventType.prescriptionUpdated
        },
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.safetyPauseSource},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: true,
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
