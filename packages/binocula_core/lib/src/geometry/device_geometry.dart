/// The runtime geometry record (`device_geometry.schema.json`): what the
/// Core knows about this device's screen, from a known profile or computed
/// for an unknown one.
library;

import 'display_profile.dart';
import 'geometry_calculator.dart';
import 'therapy_geometry.dart';

/// Where a [DeviceGeometry] came from.
enum GeometrySource {
  /// A row of `display_profiles.json`.
  knownProfile,

  /// Computed from platform-reported density; F1 must confirm the size.
  computedUnconfirmed,

  /// Computed and confirmed by the parent with F1's physical-size check.
  computedConfirmed,
}

/// Runtime geometry record.
final class DeviceGeometry {
  /// Creates a record. Prefer [DeviceGeometry.fromProfile] or
  /// [DeviceGeometry.computed].
  const DeviceGeometry({
    required this.deviceId,
    required this.platform,
    required this.formFactor,
    required this.source,
    required this.pxPerCm,
    required this.platformReportedPxPerCm,
    required this.landscapePx,
    required this.widthCm,
    required this.heightCm,
    required this.refreshHz,
    required this.tier,
    required this.defaultDistanceCm,
    required this.allowedDistanceCm,
    required this.therapyAllowed,
    required this.therapyBlockedReasons,
    required this.maxNits,
    required this.brightnessTargetFraction,
    required this.confirmedByUser,
    required this.geometryVersion,
    required this.updatedAt,
  });

  /// The same screen inside a viewer that holds it at a fixed apparent
  /// [distanceCm] (the lens focal distance, from feature F8). The default
  /// distance becomes that value and the allowed range a 10 percent band
  /// around it, because the child cannot move relative to the screen; the
  /// flat-screen range no longer applies. Everything else is unchanged.
  DeviceGeometry inViewer({required double distanceCm}) {
    if (distanceCm <= 0) {
      throw ArgumentError.value(distanceCm, 'distanceCm', 'must be positive');
    }
    return DeviceGeometry(
      deviceId: deviceId,
      platform: platform,
      formFactor: formFactor,
      source: source,
      pxPerCm: pxPerCm,
      platformReportedPxPerCm: platformReportedPxPerCm,
      landscapePx: landscapePx,
      widthCm: widthCm,
      heightCm: heightCm,
      refreshHz: refreshHz,
      tier: tier,
      defaultDistanceCm: distanceCm,
      allowedDistanceCm: [distanceCm * 0.9, distanceCm * 1.1],
      therapyAllowed: therapyAllowed,
      therapyBlockedReasons: therapyBlockedReasons,
      maxNits: maxNits,
      brightnessTargetFraction: brightnessTargetFraction,
      confirmedByUser: confirmedByUser,
      geometryVersion: geometryVersion,
      updatedAt: updatedAt,
    );
  }

  /// Builds the record for a known device from its profile. If
  /// [platformReportedPxPerCm] differs from the profile by more than 3
  /// percent the profile still wins (README rule 1); the caller logs it.
  factory DeviceGeometry.fromProfile(
    DisplayProfile profile, {
    required String deviceId,
    required String geometryVersion,
    required String updatedAt,
    double? platformReportedPxPerCm,
  }) =>
      DeviceGeometry(
        deviceId: deviceId,
        platform: profile.platform,
        formFactor: profile.formFactor,
        source: GeometrySource.knownProfile,
        pxPerCm: profile.pxPerCm,
        platformReportedPxPerCm: platformReportedPxPerCm,
        landscapePx: profile.landscapePx,
        widthCm: profile.widthCm,
        heightCm: profile.heightCm,
        refreshHz: profile.refreshHz,
        tier: profile.tier,
        defaultDistanceCm: profile.defaultDistanceCm,
        allowedDistanceCm: profile.allowedDistanceCm,
        therapyAllowed: profile.therapyAllowed,
        therapyBlockedReasons: profile.therapyBlockedReasons,
        maxNits: profile.deviceMaxNits,
        brightnessTargetFraction: profile.brightnessTargetFraction,
        confirmedByUser: true,
        geometryVersion: geometryVersion,
        updatedAt: updatedAt,
      );

  /// Builds the record for an unknown device from platform facts (README
  /// rule 2). [tier] defaults to 2 because an unknown device has not been
  /// measured; the app may raise it after a performance probe.
  factory DeviceGeometry.computed({
    required TherapyGeometry geometry,
    required String deviceId,
    required String platform,
    required String formFactor,
    required List<int> landscapePx,
    required double platformReportedPxPerCm,
    required int refreshHz,
    required String updatedAt,
    int tier = 2,
    double? maxNits,
    bool confirmed = false,
  }) {
    final n = computeDeviceNumbers(
      geometry: geometry,
      formFactor: formFactor,
      landscapePx: landscapePx,
      pxPerCmOverride: platformReportedPxPerCm,
    );
    return DeviceGeometry(
      deviceId: deviceId,
      platform: platform,
      formFactor: formFactor,
      source: confirmed
          ? GeometrySource.computedConfirmed
          : GeometrySource.computedUnconfirmed,
      pxPerCm: platformReportedPxPerCm,
      platformReportedPxPerCm: platformReportedPxPerCm,
      landscapePx: n.landscapePx,
      widthCm: roundTo(n.widthCm, 2),
      heightCm: roundTo(n.heightCm, 2),
      refreshHz: refreshHz,
      tier: tier,
      defaultDistanceCm: n.defaultDistanceCm,
      allowedDistanceCm: [
        roundTo(n.allowedDistanceCm[0], 1),
        roundTo(n.allowedDistanceCm[1], 1)
      ],
      therapyAllowed: n.therapyAllowed,
      therapyBlockedReasons: n.therapyBlockedReasons,
      maxNits: maxNits,
      brightnessTargetFraction: maxNits == null
          ? null
          : roundTo(brightnessFraction(geometry.targetNits, maxNits), 3),
      confirmedByUser: confirmed,
      geometryVersion: geometry.version,
      updatedAt: updatedAt,
    );
  }

  /// Stable device identifier (opaque, per install).
  final String deviceId;

  /// `ios` or `android`.
  final String platform;

  /// `phone`, `smallTablet` or `tablet`.
  final String formFactor;

  /// Provenance.
  final GeometrySource source;

  /// Pixels per centimetre in use.
  final double pxPerCm;

  /// What the platform reported, for the discrepancy log.
  final double? platformReportedPxPerCm;

  /// `[long, short]` pixels.
  final List<int> landscapePx;

  /// Physical width in landscape.
  final double widthCm;

  /// Physical height in landscape.
  final double heightCm;

  /// Display refresh rate.
  final int refreshHz;

  /// Performance tier.
  final int tier;

  /// Default viewing distance.
  final double defaultDistanceCm;

  /// `[closest, farthest]` allowed distances.
  final List<double> allowedDistanceCm;

  /// Whether therapy mode may start.
  final bool therapyAllowed;

  /// Reasons when it may not.
  final List<String> therapyBlockedReasons;

  /// Peak brightness if known.
  final double? maxNits;

  /// Brightness fraction for the luminance target if known.
  final double? brightnessTargetFraction;

  /// True for known profiles and confirmed computed ones.
  final bool confirmedByUser;

  /// Version of the constants used.
  final String geometryVersion;

  /// Timestamp string.
  final String updatedAt;

  /// JSON form matching `device_geometry.schema.json`.
  Map<String, Object?> toJson() => <String, Object?>{
        'deviceId': deviceId,
        'platform': platform,
        'formFactor': formFactor,
        'source': source.name,
        'pxPerCm': pxPerCm,
        if (platformReportedPxPerCm != null)
          'platformReportedPxPerCm': platformReportedPxPerCm,
        'landscapePx': landscapePx,
        'widthCm': widthCm,
        'heightCm': heightCm,
        'refreshHz': refreshHz,
        'tier': tier,
        'defaultDistanceCm': defaultDistanceCm,
        'allowedDistanceCm': allowedDistanceCm,
        'therapyAllowed': therapyAllowed,
        'therapyBlockedReasons': therapyBlockedReasons,
        if (maxNits != null) 'maxNits': maxNits,
        if (brightnessTargetFraction != null)
          'brightnessTargetFraction': brightnessTargetFraction,
        'confirmedByUser': confirmedByUser,
        'geometryVersion': geometryVersion,
        'updatedAt': updatedAt,
      };

  /// Parses the JSON form.
  factory DeviceGeometry.fromJson(Map<String, Object?> j) => DeviceGeometry(
        deviceId: j['deviceId']! as String,
        platform: j['platform']! as String,
        formFactor: j['formFactor']! as String,
        source: GeometrySource.values.byName(j['source']! as String),
        pxPerCm: (j['pxPerCm']! as num).toDouble(),
        platformReportedPxPerCm:
            (j['platformReportedPxPerCm'] as num?)?.toDouble(),
        landscapePx: (j['landscapePx']! as List<Object?>).cast<int>(),
        widthCm: (j['widthCm']! as num).toDouble(),
        heightCm: (j['heightCm']! as num).toDouble(),
        refreshHz: j['refreshHz']! as int,
        tier: j['tier']! as int,
        defaultDistanceCm: (j['defaultDistanceCm']! as num).toDouble(),
        allowedDistanceCm: (j['allowedDistanceCm']! as List<Object?>)
            .map((e) => (e! as num).toDouble())
            .toList(),
        therapyAllowed: j['therapyAllowed']! as bool,
        therapyBlockedReasons:
            ((j['therapyBlockedReasons'] ?? const <Object?>[]) as List<Object?>)
                .cast<String>(),
        maxNits: (j['maxNits'] as num?)?.toDouble(),
        brightnessTargetFraction:
            (j['brightnessTargetFraction'] as num?)?.toDouble(),
        confirmedByUser: j['confirmedByUser']! as bool,
        geometryVersion: j['geometryVersion']! as String,
        updatedAt: j['updatedAt']! as String,
      );
}
