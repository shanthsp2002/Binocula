/// Cardboard-style phone viewers F8 knows how to drive (design section 6,
/// F8; requirements D1, S6).
///
/// A viewer is two lenses in front of a phone. What the encoder needs from
/// it is the lens separation (the optical centres the two half-images must
/// sit under), the screen-to-lens distance (which sets the apparent
/// viewing distance for the Core's geometry) and the lens distortion the
/// shader must pre-compensate. What the safety gate needs is the IPD range
/// the viewer accommodates, the phone sizes it holds, and the maker's age
/// guidance.
///
/// The distortion and dimension values here follow the published viewer
/// profiles; the age guidance fields are left for the product team to fill
/// from each maker's current labelling before release, so the gate never
/// asserts a figure nobody has checked.
library;

/// One viewer.
final class ViewerProfile {
  /// Creates a profile.
  const ViewerProfile({
    required this.id,
    required this.name,
    required this.lensSeparationMm,
    required this.screenToLensMm,
    required this.lensDistortion,
    required this.ipdRangeMm,
    required this.phoneWidthRangeCm,
    required this.adjustableLenses,
    this.vendorMinAgeYears,
  });

  /// Parses [toJson].
  factory ViewerProfile.fromJson(Map<String, Object?> j) => ViewerProfile(
        id: j['id']! as String,
        name: j['name']! as String,
        lensSeparationMm: (j['lensSeparationMm']! as num).toDouble(),
        screenToLensMm: (j['screenToLensMm']! as num).toDouble(),
        lensDistortion: (j['lensDistortion']! as List)
            .map((e) => (e as num).toDouble())
            .toList(),
        ipdRangeMm: (j['ipdRangeMm']! as List)
            .map((e) => (e as num).toDouble())
            .toList(),
        phoneWidthRangeCm: (j['phoneWidthRangeCm']! as List)
            .map((e) => (e as num).toDouble())
            .toList(),
        adjustableLenses: j['adjustableLenses']! as bool,
        vendorMinAgeYears: j['vendorMinAgeYears'] as int?,
      );

  /// Stable id.
  final String id;

  /// Shown to the parent.
  final String name;

  /// Distance between lens centres.
  final double lensSeparationMm;

  /// Screen to lens, which the eye sees as the focal distance.
  final double screenToLensMm;

  /// Brown-Conrady `[k1, k2]` the shader pre-compensates.
  final List<double> lensDistortion;

  /// `[min, max]` interpupillary distance the viewer serves comfortably.
  final List<double> ipdRangeMm;

  /// `[min, max]` phone width the shell holds.
  final List<double> phoneWidthRangeCm;

  /// Lenses slide to match the eyes.
  final bool adjustableLenses;

  /// The maker's minimum age, or null when not yet entered.
  final int? vendorMinAgeYears;

  /// Apparent viewing distance for the Core geometry, in centimetres: a
  /// point on the screen subtends the angle it would at the lens focal
  /// distance.
  double get effectiveDistanceCm => screenToLensMm / 10.0;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'lensSeparationMm': lensSeparationMm,
        'screenToLensMm': screenToLensMm,
        'lensDistortion': lensDistortion,
        'ipdRangeMm': ipdRangeMm,
        'phoneWidthRangeCm': phoneWidthRangeCm,
        'adjustableLenses': adjustableLenses,
        if (vendorMinAgeYears != null) 'vendorMinAgeYears': vendorMinAgeYears,
      };
}

/// Viewers shipped with F8. More arrive as data.
const List<ViewerProfile> builtInViewers = [
  ViewerProfile(
    id: 'cardboard_v1',
    name: 'Cardboard (2014 style)',
    lensSeparationMm: 60,
    screenToLensMm: 42,
    lensDistortion: [0.441, 0.156],
    ipdRangeMm: [55, 65],
    phoneWidthRangeCm: [11.0, 14.0],
    adjustableLenses: false,
  ),
  ViewerProfile(
    id: 'cardboard_v2',
    name: 'Cardboard (2015 style)',
    lensSeparationMm: 64,
    screenToLensMm: 39,
    lensDistortion: [0.34, 0.55],
    ipdRangeMm: [58, 70],
    phoneWidthRangeCm: [12.0, 16.0],
    adjustableLenses: false,
  ),
  ViewerProfile(
    id: 'adjustable_generic',
    name: 'Adjustable plastic viewer',
    lensSeparationMm: 62,
    screenToLensMm: 45,
    lensDistortion: [0.2, 0.1],
    ipdRangeMm: [48, 72],
    phoneWidthRangeCm: [12.0, 16.5],
    adjustableLenses: true,
  ),
];

/// The viewer with [id], or null.
ViewerProfile? viewerById(String id) =>
    builtInViewers.where((v) => v.id == id).firstOrNull;
