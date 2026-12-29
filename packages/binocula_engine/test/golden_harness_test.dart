/// Tests for the Dart half of the golden harness: every manifest case maps
/// to a schema-valid parameter set, the mapping matches the brief's table,
/// and the frame comparison applies RENDER.md section 9.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:binocula_engine/golden_harness.dart';
import 'package:json_schema/json_schema.dart';
import 'package:test/test.dart';

/// The repository root: `BINOCULA_REPO_ROOT` if set, else the nearest
/// ancestor of the working directory holding `Specs/`.
Directory repoRoot() {
  final env = Platform.environment['BINOCULA_REPO_ROOT'];
  if (env != null) return Directory(env);
  var dir = Directory.current;
  while (!File('${dir.path}/Specs/render/goldens/manifest.json').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('Specs/ not found above ${Directory.current.path}');
    }
    dir = parent;
  }
  return dir;
}

Map<String, Object?> readJson(String relative) =>
    jsonDecode(File('${repoRoot().path}/$relative').readAsStringSync())
        as Map<String, Object?>;

void main() {
  final manifest =
      GoldenManifest.fromJson(readJson('Specs/render/goldens/manifest.json'));
  final schemas = <String, Map<String, Object?>>{
    for (final name in ['engine_params.schema.json', 'common.schema.json'])
      name: readJson('Specs/schemas/$name'),
  };
  final schema = JsonSchema.create(schemas['engine_params.schema.json']!,
      refProvider:
          RefProvider.sync((ref) => schemas[Uri.parse(ref).pathSegments.last]));

  test('manifest parses: 24 cases at the spec frame size', () {
    expect(manifest.specVersion, '1.0.0');
    expect(manifest.frameWidthPx, 320);
    expect(manifest.frameHeightPx, 180);
    expect(manifest.cases, hasLength(24));
    expect(manifest.forEngine('ios'), hasLength(24));
    expect(manifest.forEngine('android'), hasLength(24));
    expect(manifest.forEngine('f8').map((c) => c.name),
        everyElement(contains('split_stereo')));
  });

  test('every case maps to schema-valid engine parameters', () {
    for (final c in manifest.cases) {
      final params = c.engineParams(
          maskTextureId: 1,
          previousMaskTextureId: c.hasPreviousMask ? 2 : null,
          widthPx: manifest.frameWidthPx,
          heightPx: manifest.frameHeightPx);
      final result = schema.validate(params);
      expect(result.isValid, isTrue,
          reason: '${c.name}: ${result.errors.join('; ')}');
    }
  });

  test('the mapping follows the brief: all-stages case', () {
    final c = manifest.cases.singleWhere((c) => c.name == '18_all_stages');
    final p = c.engineParams(maskTextureId: 7, widthPx: 320, heightPx: 180);
    expect(p['amblyopicEye'], 'left');
    expect(p['fellowContrast'], 0.15);
    expect(p['meanLuminanceWindowFrames'], 1);
    final mask = p['mask']! as Map<String, Object?>;
    expect(mask['textureId'], 7);
    expect(mask['previousTextureId'], isNull);
    expect(mask['crossFade'], 1.0);
    final enc = p['encoder']! as Map<String, Object?>;
    expect(enc['type'], 'anaglyph');
    expect(enc['amblyopicChannel'], 'red');
    expect((enc['calibrationMatrix']! as List<double>)[0], 0.96);
    final stages = p['stages']! as Map<String, Object?>;
    final blur = stages['fixationBlur']! as Map<String, Object?>;
    expect(blur['center'], {'x': 0.5, 'y': 0.5});
    expect(blur['radiusPx'], 50.0);
    expect(blur['sigmaPx'], 18.0);
    expect(blur['featherPx'], 10.0);
    expect(blur['budgetMs'], harnessBlurBudgetMs);
    expect((stages['vignette']! as Map<String, Object?>)['strength'], 0.3);
    expect(stages.containsKey('colorMatrix'), isFalse);
  });

  test('cross-fade case needs and carries the previous mask', () {
    final c =
        manifest.cases.singleWhere((c) => c.name == '11_blobs_crossfade_half');
    expect(c.hasPreviousMask, isTrue);
    expect(() => c.engineParams(maskTextureId: 1, widthPx: 320, heightPx: 180),
        throwsArgumentError);
    final mask = c.engineParams(
        maskTextureId: 1,
        previousMaskTextureId: 2,
        widthPx: 320,
        heightPx: 180)['mask']! as Map<String, Object?>;
    expect(mask['previousTextureId'], 2);
    expect(mask['crossFade'], 0.5);
  });

  test('split-stereo cases map ipd and lens', () {
    final c = manifest.cases
        .singleWhere((c) => c.name == '23_split_stereo_distortion');
    final enc = c.engineParams(
        maskTextureId: 1,
        widthPx: 320,
        heightPx: 180)['encoder']! as Map<String, Object?>;
    expect(enc['type'], 'splitStereo');
    expect(enc['ipdPx'], 0.0);
    expect(enc['lensDistortion'], [0.15, 0.02]);
    expect(enc.containsKey('calibrationMatrix'), isFalse);
  });

  test('frame comparison: any pixel over tolerance fails, alpha ignored', () {
    final a = Uint8List.fromList([10, 20, 30, 255, 100, 110, 120, 255]);
    final b = Uint8List.fromList([12, 20, 30, 0, 100, 110, 120, 255]);
    final ok = compareFrames(a, b, widthPx: 2, heightPx: 1, tolerance: 2);
    expect(ok.passed, isTrue);
    expect(ok.maxDelta, 2);
    final c = Uint8List.fromList([10, 20, 30, 255, 100, 110, 125, 255]);
    final bad = compareFrames(a, c, widthPx: 2, heightPx: 1, tolerance: 4);
    expect(bad.passed, isFalse);
    expect(bad.failingPixels, 1);
    expect(bad.maxDelta, 5);
    expect(bad.firstFailure, (1, 0));
    expect(
        () => compareFrames(a, Uint8List(4),
            widthPx: 2, heightPx: 1, tolerance: 2),
        throwsArgumentError);
  });

  test('mask image to RG8 keeps red and green only', () {
    final rgba = Uint8List.fromList([255, 0, 0, 255, 0, 128, 0, 255]);
    expect(maskRg8FromImage(rgba, widthPx: 2, heightPx: 1, channels: 4),
        [255, 0, 0, 128]);
    final rgb = Uint8List.fromList([7, 9, 0]);
    expect(maskRg8FromImage(rgb, widthPx: 1, heightPx: 1, channels: 3), [7, 9]);
  });
}
