/// Binocula application entry point: the Flutter side of the composition
/// root (docs/design/app-shell-plan.md, workstream A).
///
/// Everything about starting the Core, listing the features, planning a
/// day and running a block lives in `binocula_shell`, where it is tested
/// headless. This file does only what needs Flutter or a platform: it
/// reads the bundled specification assets, describes the device, builds
/// the platform adapters in `lib/src/adapters.dart`, boots the shell and
/// hands the runtime to the screens in `lib/src/ui`.
library;

import 'dart:convert';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/adapters.dart';
import 'src/services.dart';
import 'src/ui/root.dart';

/// Starts the app.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = await bootServices();
  runApp(BinoculaApp(services: services));
}

/// Boots the Core with the platform adapters and wraps it in the services
/// the screens use. The database lives in the application support
/// directory and is keyed from secure storage; both paths are platform
/// work the adapters file names as open.
Future<AppServices> bootServices() async {
  final specs = await loadSpecAssets();
  final runtime = await Bootstrap.start(BootstrapConfig(
    databasePath: await databasePath(),
    encryptionKey: await databaseKey(),
    specs: specs,
    device: await describeDevice(),
    keyStore: PlatformKeyStore(),
    clock: SystemClock(),
    notifications: LocalNotificationBackend(),
    validation: validationModeForBuild(),
    logSink: debugLogSink,
  ));
  final ports = buildFeaturePorts();
  FeatureSet? features;
  if (runtime.child != null) {
    features = FeatureSet.build(runtime, ports);
    await features.loadInto(runtime);
  }
  return AppServices(
    runtime: runtime,
    engineFactory: platformEngineFactory,
    ports: ports,
    newId: newUuid,
    pickVideo: pickVideo,
    features: features,
  );
}

/// Reads the schemas and device tables that `tools/sync_app_assets.py`
/// copies into `assets/specs`.
Future<SpecAssets> loadSpecAssets() async {
  Future<Map<String, Object?>> read(String name) async =>
      jsonDecode(await rootBundle.loadString('assets/specs/$name'))
          as Map<String, Object?>;
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final schemaFiles = manifest
      .listAssets()
      .where((a) => a.startsWith('assets/specs/') && a.endsWith('.schema.json'))
      .toList();
  return SpecAssets(
    schemas: {
      for (final path in schemaFiles)
        path.split('/').last: await read(path.split('/').last),
    },
    displayProfiles: await read('display_profiles.json'),
    therapyGeometry: await read('therapy_geometry.json'),
  );
}

/// Strict validation outside release builds (plan, decision table).
ValidationMode validationModeForBuild() =>
    kReleaseMode ? ValidationMode.permissive : ValidationMode.strict;

/// Kernel logs to the debug console.
void debugLogSink(
    String level, String tag, String message, Map<String, Object?>? fields) {
  debugPrint('[$level] $tag: $message ${fields ?? ''}');
}
