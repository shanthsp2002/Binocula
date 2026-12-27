/// Known-device profiles from `Specs/devices/display_profiles.json`.
///
/// The app bundles the generated file; the Core only reads it. A profile is
/// looked up by the platform's model identifier mapped to the profile id (the
/// mapping table lives with the app, since identifiers differ per platform).
library;

/// One generated profile, kept as the parsed JSON plus typed accessors for
/// the fields the Core uses at runtime.
final class DisplayProfile {
  /// Wraps a profile object from the generated file.
  DisplayProfile(this.json);

  /// The raw profile.
  final Map<String, Object?> json;

  Map<String, Object?> get _physical =>
      json['physical']! as Map<String, Object?>;
  Map<String, Object?> get _viewing => json['viewing']! as Map<String, Object?>;
  Map<String, Object?> get _render =>
      json['renderPxAtDefault']! as Map<String, Object?>;

  /// Profile id, e.g. `iphone_12`.
  String get id => json['id']! as String;

  /// `ios` or `android`.
  String get platform => json['platform']! as String;

  /// `phone`, `smallTablet` or `tablet`.
  String get formFactor => json['formFactor']! as String;

  /// Performance tier 1 or 2.
  int get tier => json['tier']! as int;

  /// Whether therapy mode may start on this device.
  bool get therapyAllowed => json['therapyAllowed']! as bool;

  /// Plain-words reasons when [therapyAllowed] is false.
  List<String> get therapyBlockedReasons =>
      (json['therapyBlockedReasons']! as List<Object?>).cast<String>();

  /// Screen diagonal.
  double get diagonalInches => (_physical['diagonalInches']! as num).toDouble();

  /// Physical width in landscape.
  double get widthCm => (_physical['widthCm']! as num).toDouble();

  /// Physical height in landscape.
  double get heightCm => (_physical['heightCm']! as num).toDouble();

  /// `[long, short]` pixels.
  List<int> get landscapePx =>
      (_physical['landscapePx']! as List<Object?>).cast<int>();

  /// Pixels per centimetre.
  double get pxPerCm => (_physical['pxPerCm']! as num).toDouble();

  /// Display refresh rate.
  int get refreshHz => _physical['refreshHz']! as int;

  /// Default viewing distance.
  double get defaultDistanceCm =>
      (_viewing['defaultDistanceCm']! as num).toDouble();

  /// `[closest, farthest]` allowed distances.
  List<double> get allowedDistanceCm =>
      (_viewing['allowedDistanceCm']! as List<Object?>)
          .map((e) => (e! as num).toDouble())
          .toList();

  /// `[closest, farthest]` tolerance band around the default.
  List<double> get toleranceDistanceCm =>
      (_viewing['toleranceDistanceCm']! as List<Object?>)
          .map((e) => (e! as num).toDouble())
          .toList();

  /// Pixels per degree at the default distance.
  double get pxPerDegAtDefault =>
      (_viewing['pxPerDegAtDefault']! as num).toDouble();

  /// Target frames per second for this tier.
  int get targetFps => _render['targetFps']! as int;

  /// Peak brightness if known.
  double? get deviceMaxNits {
    final b = json['brightness'];
    if (b is Map<String, Object?>) {
      return (b['deviceMaxNits']! as num).toDouble();
    }
    return null;
  }

  /// Brightness fraction for the target luminance if known.
  double? get brightnessTargetFraction {
    final b = json['brightness'];
    if (b is Map<String, Object?>) {
      return (b['targetFraction']! as num).toDouble();
    }
    return null;
  }
}

/// The catalogue of known profiles.
final class DisplayProfiles {
  DisplayProfiles._(this.geometryVersion, this._byId);

  /// Parses the generated file.
  factory DisplayProfiles.fromJson(Map<String, Object?> json) {
    final byId = <String, DisplayProfile>{};
    for (final p
        in (json['profiles']! as List<Object?>).cast<Map<String, Object?>>()) {
      final profile = DisplayProfile(p);
      byId[profile.id] = profile;
    }
    return DisplayProfiles._(json['geometryVersion']! as String, byId);
  }

  /// Version of the therapy constants the file was generated from.
  final String geometryVersion;

  final Map<String, DisplayProfile> _byId;

  /// Profile by id, or null if unknown.
  DisplayProfile? byId(String id) => _byId[id];

  /// All profiles.
  Iterable<DisplayProfile> get all => _byId.values;
}
