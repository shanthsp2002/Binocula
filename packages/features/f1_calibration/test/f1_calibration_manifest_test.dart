/// Checks that the Dart manifest of f1_calibration and its manifest.json agree.
///
/// manifest.json is what the schema validator and the dependency lint read;
/// the Dart manifest is what the Kernel reads at runtime. They must be the
/// same document, so this test compares them field by field.
library;

import 'dart:convert';
import 'dart:io';

import 'package:f1_calibration/f1_calibration.dart';
import 'package:test/test.dart';

/// Finds this package's manifest.json whether tests run from the package or
/// from the workspace root.
File manifestFile() {
  for (final candidate in [
    'manifest.json',
    'packages/features/f1_calibration/manifest.json'
  ]) {
    final f = File(candidate);
    if (f.existsSync()) return f;
  }
  throw StateError('manifest.json not found from ${Directory.current.path}');
}

void main() {
  test('Dart manifest equals manifest.json', () {
    final json =
        jsonDecode(manifestFile().readAsStringSync()) as Map<String, Object?>;
    final dart = F1CalibrationFeature(deviceId: "test").manifest.toJson();
    for (final key in json.keys) {
      final a = json[key];
      final b = dart[key];
      if (a is List && b is List) {
        expect(b.toSet(), a.toSet(), reason: key);
      } else {
        expect(b, a, reason: key);
      }
    }
    expect(dart.keys.toSet(), json.keys.toSet());
  });
}
