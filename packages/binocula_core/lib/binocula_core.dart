/// Binocula Core.
///
/// The Core owns five things and nothing else: the therapy engine (prescription,
/// session plan, contrast ramp, ticks), the geometry converter, the dose
/// ledger, local storage with security, and the kernel that loads plug-ins.
/// Everything else is a feature package that registers through
/// `package:binocula_kit`.
///
/// Module map (design document section 5):
/// - `src/common`: clocks and formatting shared by every module.
/// - `src/store`: SQLite database, Core schema, namespaced settings.
/// - `src/security`: key store, install keys, parent gate.
/// - `src/ledger`: canonical JSON, hash chain, append-only dose ledger, daily summaries.
/// - `src/geometry`: device profiles and degrees-to-pixels conversion.
/// - `src/therapy`: prescription, contrast ramp, mask generator, session engine.
/// - `src/kernel`: feature loading, event bus, capabilities.
library;

export 'src/common/clock.dart';
export 'src/core_version.dart';
export 'src/geometry/device_geometry.dart';
export 'src/geometry/display_profile.dart';
export 'src/geometry/geometry_calculator.dart';
export 'src/geometry/geometry_service.dart';
export 'src/geometry/therapy_geometry.dart';
export 'src/kernel/capabilities.dart';
export 'src/kernel/content_catalog.dart';
export 'src/kernel/display_modes.dart';
export 'src/kernel/event_bus.dart';
export 'src/kernel/event_validator.dart';
export 'src/kernel/feature_state.dart';
export 'src/kernel/kernel.dart';
export 'src/kernel/ledger_exporter.dart';
export 'src/kernel/scheduler.dart';
export 'src/kernel/semver.dart';
export 'src/kernel/sensor_hub.dart';
export 'src/kernel/stage_controller.dart';
export 'src/ledger/canonical_json.dart';
export 'src/ledger/daily_summary.dart';
export 'src/ledger/hash_chain.dart';
export 'src/ledger/ledger.dart';
export 'src/security/key_store.dart';
export 'src/security/parent_gate.dart';
export 'src/security/signatures.dart';
export 'src/store/child_profile_store.dart';
export 'src/store/core_schema.dart';
export 'src/store/database.dart';
export 'src/store/settings_store.dart';
export 'src/therapy/contrast_ramp.dart';
export 'src/therapy/contrast_state_store.dart';
export 'src/therapy/engine_params.dart';
export 'src/therapy/mask_generator.dart';
export 'src/therapy/prescription.dart';
export 'src/therapy/prescription_intake.dart';
export 'src/therapy/prescription_store.dart';
export 'src/therapy/safety_pauses.dart';
export 'src/therapy/session_engine.dart';
export 'src/therapy/session_plan.dart';
export 'src/therapy/therapy_gate.dart';
