/// Checks that the Dart manifest of f5_clinician and its manifest.json agree.
///
/// manifest.json is what the schema validator and the dependency lint read;
/// the Dart manifest is what the Kernel reads at runtime. They must be the
/// same document, so this test compares them field by field.
library;

import 'dart:convert';
import 'dart:io';

import 'package:f5_clinician/f5_clinician.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Finds this package's manifest.json whether tests run from the package or
/// from the workspace root.
File manifestFile() {
  for (final candidate in [
    'manifest.json',
    'packages/features/f5_clinician/manifest.json'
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
    final dart = F5ClinicianFeature(transport: FakePortal(), childId: childId)
        .manifest
        .toJson();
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
