/// Display-mode encoders (RENDER.md section 7; design section 5.4).
///
/// The Core renders `anaglyph` itself. A feature may add another mode,
/// such as F8's side-by-side `splitStereo` for cardboard viewers, by
/// registering a [DisplayModeEncoder]. The encoder does no rendering: it
/// computes the `encoder` object of the engine parameters
/// (`engine_params.schema.json`) for a given screen, and the native engine
/// applies it in its shader.
library;

/// What the session shell knows about the screen when it asks for
/// encoder parameters.
final class EncoderRequest {
  /// Creates a request.
  const EncoderRequest({
    required this.viewportWidthPx,
    required this.viewportHeightPx,
    required this.pxPerCm,
    required this.amblyopicEye,
  });

  /// Viewport width in device pixels (landscape).
  final int viewportWidthPx;

  /// Viewport height in device pixels.
  final int viewportHeightPx;

  /// The screen's pixel density.
  final double pxPerCm;

  /// `left` or `right`.
  final String amblyopicEye;
}

/// A display mode a feature provides. Registered with
/// `registry.addDisplayMode` under the `displayMode` extension point.
abstract interface class DisplayModeEncoder {
  /// The mode name as `common.schema.json#/$defs/displayMode` spells it
  /// (`splitStereo`); `anaglyph` is the Core's and cannot be replaced.
  String get mode;

  /// The `encoder` object of the engine parameters for [request], valid
  /// against `engine_params.schema.json`. Throws when the mode cannot run
  /// on this screen; the shell then falls back to `anaglyph`.
  Map<String, Object?> encoderParams(EncoderRequest request);
}
