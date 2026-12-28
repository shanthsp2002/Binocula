/// Display modes the session shell can choose from: `anaglyph` from the
/// Core and any mode a feature registered (RENDER.md section 7).
library;

import 'package:binocula_kit/binocula_kit.dart';

import '../therapy/engine_params.dart';

/// Modes the schemas allow a feature to provide.
const Set<String> featureDisplayModes = {'splitStereo'};

/// Registered encoders by mode.
final class DisplayModeRegistry {
  final Map<String, (String ownerId, DisplayModeEncoder encoder)> _modes =
      <String, (String, DisplayModeEncoder)>{};

  /// Modes available now, `anaglyph` first.
  List<String> get modes => ['anaglyph', ..._modes.keys];

  /// The feature providing [mode], or null (also for `anaglyph`).
  String? ownerOf(String mode) => _modes[mode]?.$1;

  /// Registers [encoder] for [ownerId]. Throws [ArgumentError] for a mode
  /// the schemas do not name and [StateError] when another feature already
  /// provides it.
  void add(String ownerId, DisplayModeEncoder encoder) {
    final mode = encoder.mode;
    if (!featureDisplayModes.contains(mode)) {
      throw ArgumentError.value(mode, 'mode',
          'not a feature display mode (${featureDisplayModes.join(', ')})');
    }
    final existing = _modes[mode];
    if (existing != null && existing.$1 != ownerId) {
      throw StateError('display mode $mode already provided by ${existing.$1}');
    }
    _modes[mode] = (ownerId, encoder);
  }

  /// Drops every mode [ownerId] registered.
  void removeOwner(String ownerId) =>
      _modes.removeWhere((_, v) => v.$1 == ownerId);

  /// Encoder parameters for [mode] on the screen in [request], or null
  /// when no feature provides the mode or its encoder refused the screen.
  /// `anaglyph` is not served here: the Core builds it from the child's
  /// filters and F1's matrix in the session config.
  EncoderParams? encoderFor(String mode, EncoderRequest request) {
    final entry = _modes[mode];
    if (entry == null) return null;
    try {
      final json = entry.$2.encoderParams(request);
      final params = EncoderParams.fromJson(json);
      if (params.toJson()['type'] != mode) return null;
      return params;
    } on Object {
      return null;
    }
  }
}
