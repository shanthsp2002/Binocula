/// Clinician Link (f5_clinician).
///
/// Pairs the device with a clinician, receives signed prescriptions, syncs the dose ledger and manages follow-up schedules.
///
/// This is the Phase 0 stub: the manifest is complete and validated, and the
/// lifecycle methods are documented no-ops. The feature's own phase fills in
/// [register] and its storage; see README.md for scope and exit gate.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Entry point of the Clinician Link feature.
final class F5ClinicianFeature implements Feature {
  /// Creates the feature. Features are constructed by the app's composition
  /// root and must not do work in the constructor.
  F5ClinicianFeature();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f5_clinician',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Clinician Link',
        description:
            'Pairs the device with a clinician, receives signed prescriptions, syncs the dose ledger and manages follow-up schedules.',
        extensionPoints: {
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.eventPublish,
          ExtensionPoint.eventSubscribe,
          ExtensionPoint.dataExport,
          ExtensionPoint.scheduler
        },
        publishes: {EventType.prescriptionUpdated},
        subscribes: {EventType.sessionEnded, EventType.adverseEventReported},
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.prescription, Capability.sync},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: true,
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
