/// BinoculaKit: the only surface a feature package may import.
///
/// Everything a plug-in needs is exported from here: the [Feature] interface,
/// the manifest and context types, event identifiers, capability and stage
/// identifiers, and the registry interfaces. The Core implements these
/// interfaces; features consume them. Nothing in this library touches a
/// platform API or the Core's internals.
///
/// Contract: `Specs/kit/KIT-1.0.md`. Version: [kitVersion].
library;

export 'src/canonical_json.dart';
export 'src/capabilities.dart';
export 'src/capability_interfaces.dart';
export 'src/content.dart';
export 'src/display_mode.dart';
export 'src/events.dart';
export 'src/export.dart';
export 'src/feature.dart';
export 'src/kit_version.dart';
export 'src/optics.dart';
export 'src/scheduler.dart';
export 'src/sensors.dart';
export 'src/stages.dart';
