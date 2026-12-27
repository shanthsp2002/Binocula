/// The GPU stage catalogue a feature may switch on (KIT-1.0.md section 7).
///
/// Stages are implemented inside the native engines (see
/// `Specs/render/RENDER.md` section 6) and are only parameterised from Dart.
/// A feature cannot add a stage; adding one is a Core release with golden
/// tests on both engines.
library;

/// Identifiers of the catalogue stages in Kit 1.0.
enum StageId {
  /// Gaussian blur of the fellow-eye image around the gaze point.
  fixationBlur,

  /// Darkens the periphery of both eye images.
  vignette,

  /// Applies a 3x3 colour matrix to both eye images.
  colorMatrix,
}

/// Parameters for a stage, in pixels where sizes are involved.
///
/// The Core converts degrees to pixels before a handle is updated; features
/// that reason in degrees use the geometry converter from the context.
typedef StageParams = Map<String, Object?>;

/// A handle to one catalogue stage, obtained from the registry.
abstract interface class StageHandle {
  /// Which stage this handle controls.
  StageId get id;

  /// True while the engine is running the stage. Becomes false if the engine
  /// drops the stage for exceeding its budget (a `StageDropped` event is also
  /// published).
  bool get isActive;

  /// Enable the stage with initial parameters.
  void enable(StageParams params);

  /// Update parameters; cheap and allowed once per frame.
  void update(StageParams params);

  /// Disable the stage.
  void disable();
}
