/// The Flutter-free composition root of the Binocula app
/// (docs/design/app-shell-plan.md).
///
/// The Flutter app in `app/binocula` implements the ports here over its
/// plugins and draws the screens; everything else about starting the Core,
/// listing the features, planning a day and running a block is in this
/// package, where it is tested headless against the Core and the features.
library;

export 'src/bootstrap.dart';
export 'src/day_planner.dart';
export 'src/engine_driver.dart';
export 'src/feature_set.dart';
export 'src/flows/calibration_setup.dart';
export 'src/flows/child_setup.dart';
export 'src/flows/content_choice.dart';
export 'src/flows/local_prescription.dart';
export 'src/flows/pin_flow.dart';
export 'src/flows/preflight.dart';
export 'src/flows/start_state.dart';
export 'src/ports.dart';
export 'src/session_coordinator.dart';
