/// Binocula application entry point: the Flutter side of the composition
/// root (docs/design/app-shell-plan.md, workstream A).
///
/// Everything about starting the Core, listing the features, planning a
/// day and running a block lives in `binocula_shell`, where it is tested
/// headless. This file does only what needs Flutter or a platform: it
/// reads the bundled specification assets, describes the device, builds
/// the platform adapters in `lib/src/adapters.dart`, boots the shell and
/// hands the runtime to the screens. Until the screens exist it shows the
/// Kernel's state of each feature.
library;

import 'dart:convert';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/adapters.dart';

/// Starts the app.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final runtime = await bootRuntime();
  runApp(BinoculaApp(runtime: runtime));
}

/// Boots the Core with the platform adapters. The database lives in the
/// application support directory and is keyed from secure storage; both
/// paths are platform work the adapters file names as open.
Future<AppRuntime> bootRuntime() async {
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
  if (runtime.child != null) {
    await FeatureSet.build(runtime, buildFeaturePorts()).loadInto(runtime);
  }
  return runtime;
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

/// The app. The parent, child and session screens of the plan's
/// workstreams C, D and F mount here; until then the root shows what the
/// Kernel loaded.
class BinoculaApp extends StatelessWidget {
  /// Creates the app over a booted [runtime].
  const BinoculaApp({required this.runtime, super.key});

  /// The booted Core.
  final AppRuntime runtime;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Binocula',
        home: Scaffold(
          appBar: AppBar(title: const Text('Binocula')),
          body: ListView(
            children: [
              ListTile(
                title: const Text('Device'),
                subtitle: Text(
                    '${runtime.deviceGeometry.deviceId}, ${runtime.deviceGeometry.source.name}, therapy ${runtime.deviceGeometry.therapyAllowed ? 'allowed' : 'blocked'}'),
              ),
              ListTile(
                title: const Text('Child'),
                subtitle: Text(runtime.child?.nickname ?? 'none yet'),
              ),
              for (final f in runtime.kernel.features)
                ListTile(
                  title: Text(f.manifest?.displayName ?? f.id),
                  subtitle: Text(f.status.name),
                ),
            ],
          ),
        ),
      );
}
