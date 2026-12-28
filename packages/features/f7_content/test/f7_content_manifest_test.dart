/// Checks that the Dart manifest of f7_content and its manifest.json agree.
///
/// manifest.json is what the schema validator and the dependency lint read;
/// the Dart manifest is what the Kernel reads at runtime. They must be the
/// same document, so this test compares them field by field.
library;

import 'dart:convert';
import 'dart:io';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f7_content/f7_content.dart';
import 'package:test/test.dart';

/// Finds this package's manifest.json whether tests run from the package or
/// from the workspace root.
File manifestFile() {
  for (final candidate in [
    'manifest.json',
    'packages/features/f7_content/manifest.json'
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
    final dart = F7ContentFeature(
      transport: _NoTransport(),
      downloader: _NoDownloader(),
      publisherKeys: const <String, List<int>>{},
      childAgeYears: 5,
    ).manifest.toJson();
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

final class _NoTransport implements CatalogTransport {
  @override
  Future<CatalogFetch?> fetch({String? etag}) async => null;
}

final class _NoDownloader implements Downloader {
  @override
  Stream<DownloadProgress> download(ContentItem item) => const Stream.empty();
  @override
  Future<void> delete(String path) async {}
}
