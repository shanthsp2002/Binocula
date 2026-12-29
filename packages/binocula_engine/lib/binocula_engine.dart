/// Dart interface to the native Dichoptic Engines (design section 5.4).
///
/// An engine owns the video decoder, the shader chain defined in
/// `Specs/render/RENDER.md`, and presentation into a Flutter texture. The Dart
/// Core drives it through [DichopticEngine] and never touches pixels. The mask
/// is generated in Dart and uploaded as a texture; the engine never generates
/// masks.
///
/// Phase 0 defines the interface. Phase 1 implements it twice (Metal, OpenGL
/// ES 3) and proves both against the goldens.
library;

/// Where the video comes from.
sealed class ContentSource {
  const ContentSource();
}

/// A video file on the device, imported by the parent.
final class LocalFileSource extends ContentSource {
  /// Creates a source for the file at [path].
  const LocalFileSource(this.path);

  /// Absolute file-system path.
  final String path;
}

/// A streaming URL (HLS or DASH), used by feature F7. DRM arrives with F7.
final class StreamSource extends ContentSource {
  /// Creates a source for [url].
  const StreamSource(this.url);

  /// The manifest URL.
  final String url;
}

/// Events the engine reports back to the Core.
sealed class EngineEvent {
  const EngineEvent();
}

/// Per-second render statistics, folded into `SessionTick`.
final class EngineStats extends EngineEvent {
  /// Creates a statistics sample.
  const EngineStats(
      {required this.frameTimeP95Ms,
      required this.droppedFrames,
      required this.positionMs});

  /// 95th percentile frame time over the last second.
  final double frameTimeP95Ms;

  /// Frames dropped in the last second.
  final int droppedFrames;

  /// Current playback position.
  final int positionMs;
}

/// The engine dropped a stage for exceeding its budget (RENDER.md section 6).
final class EngineStageDropped extends EngineEvent {
  /// Creates the event for [stageId] with the measured and budget times.
  const EngineStageDropped(
      {required this.stageId,
      required this.measuredMs,
      required this.budgetMs});

  /// Stage identifier as in `engine_params.schema.json#/properties/stages`.
  final String stageId;

  /// Measured GPU time per frame.
  final double measuredMs;

  /// Declared budget.
  final double budgetMs;
}

/// A decoder, GPU or presentation failure.
final class EngineFailure extends EngineEvent {
  /// Creates a failure event.
  const EngineFailure(
      {required this.code, required this.message, required this.fatal});

  /// Short machine-readable code.
  final String code;

  /// Human-readable detail for the diagnostic log.
  final String message;

  /// True if playback cannot continue.
  final bool fatal;
}

/// Playback reached the end of the content.
final class EngineEnded extends EngineEvent {
  /// Creates the event.
  const EngineEnded();
}

/// The engine contract. One instance per session.
///
/// All methods are called from the Dart main isolate; the engine does its work
/// on its own threads and never blocks the caller for longer than a frame.
abstract interface class DichopticEngine {
  /// Creates the output texture and returns its id for a Flutter `Texture`
  /// widget. Must be called once before [load].
  Future<int> createTexture({required int widthPx, required int heightPx});

  /// Loads content. Resolves when the first frame is decodable.
  Future<void> load(ContentSource source);

  /// Starts or resumes playback.
  Future<void> play();

  /// Pauses playback; the last frame stays on screen.
  Future<void> pause();

  /// Seeks to [position].
  Future<void> seek(Duration position);

  /// Uploads an RG8 mask texture of the viewport size (RENDER.md section 3)
  /// and returns its handle for `engine_params.mask.textureId`.
  Future<int> uploadMask(List<int> rg8Bytes,
      {required int widthPx, required int heightPx});

  /// Replaces the full parameter set. [paramsJson] validates against
  /// `Specs/schemas/engine_params.schema.json`. Cheap; may be called per frame
  /// for cross-fade and gaze updates.
  void setParams(Map<String, Object?> paramsJson);

  /// Engine events: statistics once per second, stage drops, failures, end.
  Stream<EngineEvent> get events;

  /// Releases the decoder, textures and threads.
  Future<void> dispose();
}

/// One presented frame read back for a test (never used in production).
final class CapturedFrame {
  /// Creates a captured frame.
  const CapturedFrame(
      {required this.widthPx, required this.heightPx, required this.rgba});

  /// Width in pixels.
  final int widthPx;

  /// Height in pixels.
  final int heightPx;

  /// Interleaved 8-bit RGBA, row-major from the top-left, `widthPx *
  /// heightPx * 4` bytes, in the frame's presented orientation.
  final List<int> rgba;
}

/// Test-only hooks for the golden harness (`docs/briefs/native-engines.md`
/// section 7). A platform engine implements this in addition to
/// [DichopticEngine]; the shell never calls these methods and production
/// builds may compile them out. Everything in `golden_harness.dart` is
/// written against this interface.
abstract interface class DichopticEngineTestHooks {
  /// Loads a single still image in place of video content: every presented
  /// frame is this picture until [DichopticEngine.load] or
  /// [DichopticEngine.dispose]. The image is decoded by the engine and
  /// treated exactly like a decoded video frame (8-bit sRGB values).
  Future<void> loadStill(List<int> pngBytes);

  /// Renders one frame with the current parameters and reads it back. The
  /// only place pixels ever cross to Dart, and it exists for the goldens.
  Future<CapturedFrame> debugCaptureFrame();
}
