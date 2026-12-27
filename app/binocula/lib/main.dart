/// Binocula application entry point and composition root.
///
/// The app package is the one place that knows which features exist. It
/// builds the list of [Feature] instances in a fixed order, hands them to the
/// Core kernel, and starts the session shell. Phase 0 ships only this
/// documented skeleton with the feature list; the kernel and the shell arrive
/// in Phase 1.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f1_calibration/f1_calibration.dart';
import 'package:f2_parent_home/f2_parent_home.dart';
import 'package:f3_fun/f3_fun.dart';
import 'package:f4_gaze/f4_gaze.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:f6_acuity/f6_acuity.dart';
import 'package:f7_content/f7_content.dart';
import 'package:f8_stereo/f8_stereo.dart';
import 'package:f9_games/f9_games.dart';
import 'package:flutter/widgets.dart';

/// The compiled-in features in registration order (design section 2).
///
/// Order matters only for deterministic registration; every feature is still
/// behind its own flag, default off until its gate passes.
List<Feature> buildFeatures() => <Feature>[
      F1CalibrationFeature(),
      F2ParentHomeFeature(),
      F3FunFeature(),
      F4GazeFeature(),
      F5ClinicianFeature(),
      F6AcuityFeature(),
      F7ContentFeature(),
      F8StereoFeature(),
      F9GamesFeature(),
    ];

/// Starts the app. Phase 1 replaces the placeholder widget with the kernel
/// bootstrap and the session shell.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Placeholder());
}

/// Temporary root widget so the skeleton builds.
class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) => const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: Text('Binocula: Phase 0 skeleton')),
      );
}
