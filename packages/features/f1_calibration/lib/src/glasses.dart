/// The glasses catalogue: which filter sits over which eye for each glasses
/// model the app offers (design section 6, F1; risk "Anaglyph crosstalk").
///
/// The encoder only distinguishes red from not-red (cyan and blue filters
/// both receive the green-plus-blue fellow image), so the catalogue is small.
/// A clinic can ship other glasses by adding a model here; the calibration
/// measures the actual leaks, so the model only fixes which eye is which.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// One glasses model.
final class GlassesModel {
  /// Creates a model.
  const GlassesModel({
    required this.id,
    required this.displayName,
    required this.leftFilter,
    required this.rightFilter,
  });

  /// Stable identifier stored with the calibration.
  final String id;

  /// Name shown to the parent.
  final String displayName;

  /// Filter over the left eye.
  final FilterColor leftFilter;

  /// Filter over the right eye.
  final FilterColor rightFilter;

  /// The eye behind the red filter.
  String get redEye => leftFilter == FilterColor.red ? 'left' : 'right';

  /// The filter that is not red (cyan or blue).
  FilterColor get otherFilter =>
      leftFilter == FilterColor.red ? rightFilter : leftFilter;
}

/// The models the app offers, in menu order. The first is the recommended
/// pair that ships in the box.
const List<GlassesModel> glassesCatalogue = <GlassesModel>[
  GlassesModel(
    id: 'red_cyan_standard',
    displayName: 'Red (left) and cyan (right), standard',
    leftFilter: FilterColor.red,
    rightFilter: FilterColor.cyan,
  ),
  GlassesModel(
    id: 'cyan_red_standard',
    displayName: 'Cyan (left) and red (right), standard',
    leftFilter: FilterColor.cyan,
    rightFilter: FilterColor.red,
  ),
  GlassesModel(
    id: 'red_blue_paper',
    displayName: 'Red (left) and blue (right), paper',
    leftFilter: FilterColor.red,
    rightFilter: FilterColor.blue,
  ),
  GlassesModel(
    id: 'blue_red_paper',
    displayName: 'Blue (left) and red (right), paper',
    leftFilter: FilterColor.blue,
    rightFilter: FilterColor.red,
  ),
];

/// Looks a model up by id; throws [ArgumentError] if unknown.
GlassesModel glassesById(String id) => glassesCatalogue.firstWhere(
      (g) => g.id == id,
      orElse: () =>
          throw ArgumentError.value(id, 'id', 'unknown glasses model'),
    );
