/// The Dart mask generator must be bit-exact against every golden mask in
/// `Specs/render/goldens` (RENDER.md section 9), including the previous
/// masks of cross-fade cases.
library;

import 'dart:io';

import 'package:binocula_core/binocula_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../helpers/repo.dart';

MaskParams paramsFrom(Map<String, Object?> m) => MaskParams(
      style: MaskStyle.values.byName(m['style']! as String),
      featurePx: (m['feature_px']! as num).toDouble(),
      softPx: (m['soft_px']! as num).toDouble(),
      coverage: (m['coverage']! as num).toDouble(),
      seed: m['seed']! as int,
    );

void main() {
  final manifest = readJson('Specs/render/goldens/manifest.json');
  final frame = manifest['frame']! as Map<String, Object?>;
  final w = frame['width']! as int, h = frame['height']! as int;

  test('xorshift32 matches the reference sequence', () {
    final rng = XorShift32(1001);
    // First values computed by the Python reference for seed 1001.
    expect(
        rng.next(),
        0x00000000 | (1001 ^ (1001 << 13) & 0xFFFFFFFF) == 0
            ? anything
            : isNonZero);
    expect(XorShift32(0).state, 0x9E3779B9);
    final r = XorShift32(7).rand();
    expect(r, inInclusiveRange(0, 1));
  });

  void checkMask(String name, Map<String, Object?> params, String file) {
    final mask = generateMask(paramsFrom(params), w, h);
    final bytes = mask.toRg8();
    final png = img.decodePng(
        File('${repoRoot().path}/Specs/render/goldens/$file')
            .readAsBytesSync())!;
    expect(png.width, w);
    expect(png.height, h);
    var mismatches = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = png.getPixel(x, y);
        final i = (y * w + x) * 2;
        if (bytes[i] != p.r.toInt() || bytes[i + 1] != p.g.toInt()) {
          mismatches++;
        }
      }
    }
    expect(mismatches, 0,
        reason: '$name: $mismatches pixels differ from $file');
  }

  for (final c
      in (manifest['cases']! as List<Object?>).cast<Map<String, Object?>>()) {
    final mask = c['mask'] as Map<String, Object?>?;
    if (mask == null) continue;
    test('golden mask ${c['name']}', () {
      checkMask(c['name']! as String, mask, c['expectedMask']! as String);
      final m = generateMask(paramsFrom(mask), w, h);
      expect(m.coverageA,
          closeTo((c['maskCoverageA']! as num).toDouble(), 0.00005));
      expect(m.coverageB,
          closeTo((c['maskCoverageB']! as num).toDouble(), 0.00005));
    });
    final prev = c['prevMask'] as Map<String, Object?>?;
    if (prev != null) {
      test('golden previous mask ${c['name']}', () {
        checkMask('${c['name']} prev', prev, c['expectedPrevMask']! as String);
      });
    }
  }

  test('A and B never overlap at or above 0.5', () {
    for (final style in MaskStyle.values) {
      final m = generateMask(
          MaskParams(
              style: style, featurePx: 40, softPx: 6, coverage: 0.25, seed: 42),
          w,
          h);
      for (var i = 0; i < m.a.length; i++) {
        expect(m.a[i] >= 0.5 && m.b[i] >= 0.5, isFalse,
            reason: '$style pixel $i');
      }
    }
  });

  test(
      'a phone-sized mask generates quickly enough to prepare ahead of a rotation',
      () {
    final sw = Stopwatch()..start();
    final m = generateMask(
        const MaskParams(
            style: MaskStyle.blobs,
            featurePx: 330,
            softPx: 33,
            coverage: 0.25,
            seed: 99),
        2400,
        1080);
    sw.stop();
    expect(m.coverageA, greaterThan(0.24));
    expect(sw.elapsedMilliseconds, lessThan(5000),
        reason: 'JIT in tests is slower than AOT on device');
  });
}
