/// The ports the Flutter app implements for the shell. Each is a thin
/// adapter over a plugin or platform API and holds no decisions
/// (app-shell-plan.md, principle 2). Tests implement them with fakes.
library;

/// What the engine renders from.
sealed class ContentRef {
  const ContentRef();
}

/// A file on the device.
final class FileContentRef extends ContentRef {
  /// Creates a reference to [path].
  const FileContentRef(this.path);

  /// Absolute path.
  final String path;
}

/// A streaming manifest (HLS or DASH), with F7.
final class StreamContentRef extends ContentRef {
  /// Creates a reference to [url].
  const StreamContentRef(this.url);

  /// Manifest URL.
  final String url;
}

/// What the engine reports back. The app maps the `binocula_engine` event
/// types onto these one to one.
sealed class EngineReport {
  const EngineReport();
}

/// Once-a-second statistics.
final class EngineStatsReport extends EngineReport {
  /// Creates a report.
  const EngineStatsReport({
    required this.positionMs,
    this.frameTimeP95Ms,
    this.droppedFrames,
  });

  /// Playback position.
  final int positionMs;

  /// 95th percentile frame time over the last second.
  final double? frameTimeP95Ms;

  /// Frames dropped in the last second.
  final int? droppedFrames;
}

/// The engine dropped a stage for exceeding its budget.
final class EngineStageDroppedReport extends EngineReport {
  /// Creates a report.
  const EngineStageDroppedReport({
    required this.stageId,
    required this.measuredMs,
    required this.budgetMs,
  });

  /// Stage id as in `engine_params.schema.json`.
  final String stageId;

  /// Measured GPU time per frame.
  final double measuredMs;

  /// Declared budget.
  final double budgetMs;
}

/// A decoder, GPU or presentation failure.
final class EngineFailureReport extends EngineReport {
  /// Creates a report.
  const EngineFailureReport({
    required this.code,
    required this.message,
    required this.fatal,
  });

  /// Short machine-readable code.
  final String code;

  /// Detail for the diagnostic log.
  final String message;

  /// True if playback cannot continue.
  final bool fatal;
}

/// Playback reached the end of the content.
final class EngineEndedReport extends EngineReport {
  /// Creates a report.
  const EngineEndedReport();
}

/// The dichoptic engine as the shell needs it: a subset of
/// `DichopticEngine` that the app adapts in a few lines. One per session.
abstract interface class EnginePort {
  /// The Flutter texture the engine presents into, for a `Texture` widget.
  /// Fixed for the port's lifetime.
  int get textureId;

  /// Loads [content]; resolves when the first frame is decodable.
  Future<void> load(ContentRef content);

  /// Uploads an RG8 mask of the viewport size and returns its handle.
  Future<int> uploadMask(List<int> rg8,
      {required int widthPx, required int heightPx});

  /// Replaces the full parameter set (`engine_params.schema.json`).
  void setParams(Map<String, Object?> paramsJson);

  /// Starts or resumes playback.
  Future<void> play();

  /// Pauses playback.
  Future<void> pause();

  /// Reports from the engine.
  Stream<EngineReport> get reports;

  /// Releases the decoder, textures and threads.
  Future<void> dispose();
}

/// Creates an engine for a session of the given viewport.
typedef EngineFactory = Future<EnginePort> Function(
    {required int viewportWidthPx, required int viewportHeightPx});

/// What the platform knows about this device at start-up.
final class DeviceDescription {
  /// Creates a description.
  const DeviceDescription({
    required this.platform,
    required this.modelId,
    required this.formFactor,
    required this.landscapePx,
    required this.pxPerCm,
    required this.refreshHz,
    this.maxNits,
    this.tier = 2,
  });

  /// `ios` or `android`.
  final String platform;

  /// The id to look up in `display_profiles.json` (the generator's device
  /// id, mapped by the app from the platform model string).
  final String modelId;

  /// `phone` or `tablet`.
  final String formFactor;

  /// Physical pixels in landscape, `[width, height]`.
  final List<int> landscapePx;

  /// Pixels per centimetre as the platform reports it.
  final double pxPerCm;

  /// Display refresh rate.
  final int refreshHz;

  /// Peak luminance if known.
  final double? maxNits;

  /// Tier when the device has no profile (2 until measured).
  final int tier;
}

/// The specification assets bundled with the app
/// (`tools/sync_app_assets.py` copies them from `Specs/`).
final class SpecAssets {
  /// Creates the bundle.
  const SpecAssets({
    required this.schemas,
    required this.displayProfiles,
    required this.therapyGeometry,
  });

  /// `Specs/schemas/*.schema.json` by file name.
  final Map<String, Map<String, Object?>> schemas;

  /// `Specs/devices/display_profiles.json`.
  final Map<String, Object?> displayProfiles;

  /// `Specs/devices/therapy_geometry.json`.
  final Map<String, Object?> therapyGeometry;
}

/// App lifecycle changes that affect a running block (design 5.10).
enum LifecycleEvent {
  /// The app left the foreground or the device locked.
  background,

  /// The app is in the foreground again.
  foreground,

  /// A call or other audio interruption began.
  callStarted,

  /// The call ended.
  callEnded,
}
