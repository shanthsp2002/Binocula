/// Phase 0 smoke test: the specification artefacts the Core will be tested
/// against in Phase 1 exist, parse, and have the expected shape.
///
/// Phase 1 replaces this with real tests: the ramp against
/// `Specs/contrast/vectors.json`, the mask generator against the golden masks,
/// the ledger hash against `examples/ledger_chain.json`, and geometry against
/// `display_profiles.json`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

/// Resolves a path relative to the repository root regardless of the
/// directory `dart test` is run from.
File repoFile(String relative) {
  var dir = Directory.current;
  while (!Directory('${dir.path}/Specs').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
          'repository root not found from ${Directory.current.path}');
    }
    dir = parent;
  }
  return File('${dir.path}/$relative');
}

Map<String, Object?> readJson(String relative) =>
    jsonDecode(repoFile(relative).readAsStringSync()) as Map<String, Object?>;

void main() {
  test('coreVersion is a semantic version', () {
    expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(coreVersion), isTrue);
  });

  test('contrast vectors parse and cover all ten rules', () {
    final vectors = readJson('Specs/contrast/vectors.json');
    final cases = vectors['cases']! as List<Object?>;
    final rules =
        cases.map((c) => (c! as Map<String, Object?>)['rule']).toSet();
    for (var rule = 1; rule <= 10; rule++) {
      expect(rules, contains(rule), reason: 'rule $rule has no vector');
    }
    expect((vectors['scenarios']! as List<Object?>).length, 1);
  });

  test('render golden manifest lists 24 cases with existing files', () {
    final manifest = readJson('Specs/render/goldens/manifest.json');
    final cases = manifest['cases']! as List<Object?>;
    expect(cases.length, 24);
    for (final c in cases.cast<Map<String, Object?>>()) {
      expect(
          repoFile('Specs/render/goldens/${c['expectedOutput']}').existsSync(),
          isTrue);
      expect(repoFile('Specs/render/goldens/${c['expectedMask']}').existsSync(),
          isTrue);
    }
  });

  test('display profiles exist for every reference device', () {
    final profiles = readJson('Specs/devices/display_profiles.json');
    final ids = (profiles['profiles']! as List<Object?>)
        .map((p) => (p! as Map<String, Object?>)['id'])
        .toSet();
    for (final ref in [
      'iphone_12',
      'ipad_9',
      'pixel_6a',
      'tab_s6_lite_2022',
      'samsung_a14',
      'redmi_note_10'
    ]) {
      expect(ids, contains(ref));
    }
  });

  test('ledger chain example has three rows with 64-hex hashes', () {
    final chain = readJson('Specs/schemas/examples/ledger_chain.json');
    final rows = chain['rows']! as List<Object?>;
    expect(rows.length, 3);
    for (final r in rows.cast<Map<String, Object?>>()) {
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(r['hash']! as String), isTrue);
    }
  });
}
