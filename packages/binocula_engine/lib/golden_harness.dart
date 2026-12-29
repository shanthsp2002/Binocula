/// The Dart half of the engine golden harness (RENDER.md section 9;
/// `docs/briefs/native-engines.md` section 7).
///
/// `Specs/render/goldens/manifest.json` describes each case in the CPU
/// reference's vocabulary (`fellow_contrast`, `blur`, `ipd_px`). The engines
/// speak `engine_params.schema.json`. This library parses the manifest,
/// turns each case into the exact parameter map an engine receives, and
/// compares a captured frame against the expected image within the
/// tolerance. It is pure Dart so that the mapping itself is tested in CI
/// without a device; the device integration test under `example/` feeds the
/// result to a real engine through [DichopticEngineTestHooks].
///
/// Nothing here decodes PNGs: the test that owns the files does that with
/// whatever image library it likes and hands over raw RGBA.
library;

import 'dart:typed_data';

import 'binocula_engine.dart' show DichopticEngineTestHooks;

/// Default GPU budget for the blur stage in the harness, milliseconds
/// (design 9.2 tier 1). Generous enough that no golden run drops a stage.
const double harnessBlurBudgetMs = 2.0;

/// Default budget for the cheap stages, milliseconds.
const double harnessStageBudgetMs = 0.5;

/// The parsed manifest.
final class GoldenManifest {
  /// Creates a manifest from its parsed fields.
  const GoldenManifest(
      {required this.specVersion,
      required this.frameWidthPx,
      required this.frameHeightPx,
      required this.cases});

  /// Parses the JSON object of `manifest.json`.
  factory GoldenManifest.fromJson(Map<String, Object?> json) {
    final frame = json['frame']! as Map<String, Object?>;
    final cases = (json['cases']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .map(GoldenCase.fromJson)
        .toList(growable: false);
    return GoldenManifest(
        specVersion: json['specVersion']! as String,
        frameWidthPx: frame['width']! as int,
        frameHeightPx: frame['height']! as int,
        cases: cases);
  }

  /// RENDER.md version the goldens were generated for.
  final String specVersion;

  /// Golden frame width.
  final int frameWidthPx;

  /// Golden frame height.
  final int frameHeightPx;

  /// Every case, in manifest order.
  final List<GoldenCase> cases;

  /// The cases a platform engine must pass, by manifest engine id (`ios`,
  /// `android`).
  List<GoldenCase> forEngine(String engine) =>
      cases.where((c) => c.appliesTo(engine)).toList(growable: false);
}

/// One golden case: the files it refers to and the parameters it renders
/// with, in engine terms.
final class GoldenCase {
  /// Creates a case from its parsed fields.
  const GoldenCase(
      {required this.name,
      required this.inputPath,
      required this.expectedOutputPath,
      required this.expectedMaskPath,
      required this.expectedPrevMaskPath,
      required this.engines,
      required this.toleranceDevice,
      required this.toleranceEmulator,
      required this.referenceParams});

  /// Parses one entry of the manifest's `cases` array.
  factory GoldenCase.fromJson(Map<String, Object?> json) => GoldenCase(
      name: json['name']! as String,
      inputPath: json['input']! as String,
      expectedOutputPath: json['expectedOutput']! as String,
      expectedMaskPath: json['expectedMask']! as String,
      expectedPrevMaskPath: json['expectedPrevMask'] as String?,
      engines: (json['engines']! as List<Object?>).cast<String>(),
      toleranceDevice: json['toleranceDevice']! as int,
      toleranceEmulator: json['toleranceEmulator']! as int,
      referenceParams: json['params']! as Map<String, Object?>);

  /// Case name, also the stem of its golden files.
  final String name;

  /// Input frame PNG, relative to the goldens directory.
  final String inputPath;

  /// Expected output PNG, relative to the goldens directory.
  final String expectedOutputPath;

  /// Expected mask PNG (RG8 as RGB, blue zero), the texture to upload.
  final String expectedMaskPath;

  /// Expected previous mask PNG for cross-fade cases, else null.
  final String? expectedPrevMaskPath;

  /// Manifest engine ids that must pass this case.
  final List<String> engines;

  /// Per-channel tolerance on a physical device.
  final int toleranceDevice;

  /// Per-channel tolerance on an emulator or simulator.
  final int toleranceEmulator;

  /// The case's parameters in the CPU reference's vocabulary, verbatim.
  final Map<String, Object?> referenceParams;

  /// Whether [engine] must pass this case.
  bool appliesTo(String engine) => engines.contains(engine);

  /// Whether the case needs a previous mask uploaded.
  bool get hasPreviousMask => expectedPrevMaskPath != null;

  /// The complete `engine_params` map for this case, valid against
  /// `Specs/schemas/engine_params.schema.json`, given the handles the engine
  /// returned from `uploadMask` for the expected mask and, for cross-fade
  /// cases, the expected previous mask.
  ///
  /// The harness is the one place the reference's names are translated, so
  /// the table in the brief and this method must agree.
  Map<String, Object?> engineParams(
      {required int maskTextureId,
      int? previousMaskTextureId,
      required int widthPx,
      required int heightPx,
      int targetFps = 60,
      double blurBudgetMs = harnessBlurBudgetMs,
      double stageBudgetMs = harnessStageBudgetMs}) {
    final p = referenceParams;
    if (hasPreviousMask && previousMaskTextureId == null) {
      throw ArgumentError.value(previousMaskTextureId, 'previousMaskTextureId',
          'case $name cross-fades and needs the previous mask uploaded');
    }
    final stages = <String, Object?>{};
    final blur = p['blur'] as Map<String, Object?>?;
    if (blur != null) {
      final center = (blur['center']! as List<Object?>).cast<num>();
      stages['fixationBlur'] = <String, Object?>{
        'enabled': true,
        'center': <String, Object?>{
          'x': center[0].toDouble(),
          'y': center[1].toDouble()
        },
        'radiusPx': (blur['radius_px']! as num).toDouble(),
        'sigmaPx': (blur['sigma_px']! as num).toDouble(),
        'featherPx': (blur['feather_px']! as num).toDouble(),
        'budgetMs': blurBudgetMs,
      };
    }
    final vignette = p['vignette'] as num?;
    if (vignette != null) {
      stages['vignette'] = <String, Object?>{
        'enabled': true,
        'strength': vignette.toDouble(),
        'budgetMs': stageBudgetMs,
      };
    }
    final colorMatrix = p['color_matrix'] as List<Object?>?;
    if (colorMatrix != null) {
      stages['colorMatrix'] = <String, Object?>{
        'enabled': true,
        'matrix': _numbers(colorMatrix),
        'budgetMs': stageBudgetMs,
      };
    }
    final Map<String, Object?> encoder;
    if (p['encoder'] == 'splitStereo') {
      encoder = <String, Object?>{
        'type': 'splitStereo',
        'ipdPx': (p['ipd_px']! as num).toDouble(),
        'lensDistortion': _numbers(p['lens']! as List<Object?>),
      };
    } else {
      encoder = <String, Object?>{
        'type': 'anaglyph',
        'amblyopicChannel': p['amblyopic_channel']! as String,
        'calibrationMatrix': _numbers(p['calibration']! as List<Object?>),
      };
    }
    return <String, Object?>{
      'amblyopicEye': p['amblyopic_eye']! as String,
      'fellowContrast': (p['fellow_contrast']! as num).toDouble(),
      // Goldens are single frames: the running mean is this frame's mean.
      'meanLuminanceWindowFrames': 1,
      'mask': <String, Object?>{
        'textureId': maskTextureId,
        'previousTextureId': hasPreviousMask ? previousMaskTextureId : null,
        'widthPx': widthPx,
        'heightPx': heightPx,
        'crossFade': (p['cross_fade']! as num).toDouble(),
      },
      'encoder': encoder,
      'stages': stages,
      'targetFps': targetFps,
    };
  }

  static List<double> _numbers(List<Object?> raw) =>
      raw.cast<num>().map((n) => n.toDouble()).toList(growable: false);
}

/// Result of comparing a captured frame with its golden.
final class FrameDiff {
  /// Creates a diff.
  const FrameDiff(
      {required this.tolerance,
      required this.maxDelta,
      required this.failingPixels,
      required this.firstFailure});

  /// The tolerance the comparison used.
  final int tolerance;

  /// Largest per-channel difference seen, 0 to 255.
  final int maxDelta;

  /// Pixels with any channel over the tolerance.
  final int failingPixels;

  /// `(x, y)` of the first failing pixel in row-major order, or null.
  final (int, int)? firstFailure;

  /// RENDER.md section 9: a frame fails if any pixel exceeds the tolerance.
  bool get passed => failingPixels == 0;

  @override
  String toString() => passed
      ? 'pass (max delta $maxDelta of $tolerance)'
      : 'fail: $failingPixels pixels over $tolerance, max delta $maxDelta, '
          'first at $firstFailure';
}

/// Compares two interleaved RGBA frames of [widthPx] by [heightPx] channel by
/// channel, ignoring alpha, under the rule in RENDER.md section 9.
FrameDiff compareFrames(Uint8List expectedRgba, Uint8List actualRgba,
    {required int widthPx, required int heightPx, required int tolerance}) {
  final n = widthPx * heightPx * 4;
  if (expectedRgba.length != n || actualRgba.length != n) {
    throw ArgumentError('frames must both be $widthPx x $heightPx RGBA '
        '($n bytes); got ${expectedRgba.length} and ${actualRgba.length}');
  }
  var maxDelta = 0;
  var failing = 0;
  (int, int)? first;
  for (var i = 0; i < n; i += 4) {
    var pixelMax = 0;
    for (var c = 0; c < 3; c++) {
      final d = (expectedRgba[i + c] - actualRgba[i + c]).abs();
      if (d > pixelMax) pixelMax = d;
    }
    if (pixelMax > maxDelta) maxDelta = pixelMax;
    if (pixelMax > tolerance) {
      failing++;
      first ??= ((i ~/ 4) % widthPx, (i ~/ 4) ~/ widthPx);
    }
  }
  return FrameDiff(
      tolerance: tolerance,
      maxDelta: maxDelta,
      failingPixels: failing,
      firstFailure: first);
}

/// Converts an RGB or RGBA mask image (the expected mask PNG, red = A,
/// green = B) into the interleaved RG8 bytes `uploadMask` takes.
Uint8List maskRg8FromImage(Uint8List pixels,
    {required int widthPx, required int heightPx, required int channels}) {
  if (channels < 2 || pixels.length != widthPx * heightPx * channels) {
    throw ArgumentError('expected $widthPx x $heightPx with $channels '
        'channels, got ${pixels.length} bytes');
  }
  final out = Uint8List(widthPx * heightPx * 2);
  for (var i = 0, o = 0; i < pixels.length; i += channels, o += 2) {
    out[o] = pixels[i];
    out[o + 1] = pixels[i + 1];
  }
  return out;
}

/// Runs one case against an engine that implements the test hooks: uploads
/// the mask(s), sets the parameters, loads the input still, captures a frame
/// and compares it. [readPng] decodes a goldens-relative path into RGBA of
/// the manifest's frame size; the caller owns image decoding.
Future<FrameDiff> runGoldenCase(
  GoldenCase c,
  GoldenManifest manifest,
  DichopticEngineTestHooks hooks, {
  required Future<Uint8List> Function(String goldensRelativePath) readPng,
  required Future<int> Function(Uint8List rg8) uploadMask,
  required void Function(Map<String, Object?> params) setParams,
  required bool onDevice,
}) async {
  final w = manifest.frameWidthPx;
  final h = manifest.frameHeightPx;
  final maskId = await uploadMask(maskRg8FromImage(
      await readPng(c.expectedMaskPath),
      widthPx: w,
      heightPx: h,
      channels: 4));
  int? prevId;
  if (c.hasPreviousMask) {
    prevId = await uploadMask(maskRg8FromImage(
        await readPng(c.expectedPrevMaskPath!),
        widthPx: w,
        heightPx: h,
        channels: 4));
  }
  setParams(c.engineParams(
      maskTextureId: maskId,
      previousMaskTextureId: prevId,
      widthPx: w,
      heightPx: h));
  await hooks.loadStill(await readPng(c.inputPath));
  final frame = await hooks.debugCaptureFrame();
  if (frame.widthPx != w || frame.heightPx != h) {
    throw StateError('${c.name}: engine captured ${frame.widthPx} x '
        '${frame.heightPx}, goldens are $w x $h');
  }
  return compareFrames(
      await readPng(c.expectedOutputPath), Uint8List.fromList(frame.rgba),
      widthPx: w,
      heightPx: h,
      tolerance: onDevice ? c.toleranceDevice : c.toleranceEmulator);
}
