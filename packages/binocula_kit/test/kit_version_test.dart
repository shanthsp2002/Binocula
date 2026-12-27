/// Keeps the Kit version constant equal to `Specs/kit/VERSION` and checks that
/// the event identifiers match the schema's list exactly.
///
/// These are the two places where the written contract and the code could
/// silently diverge; both are cheap to check on every pull request.
library;

import 'dart:convert';
import 'dart:io';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

/// Resolves a path relative to the repository root regardless of the
/// directory `dart test` is run from (workspace root or the package).
File repoFile(String relative) {
  var dir = Directory.current;
  while (!File('${dir.path}/pubspec.yaml').existsSync() ||
      !Directory('${dir.path}/Specs').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
          'repository root not found from ${Directory.current.path}');
    }
    dir = parent;
  }
  return File('${dir.path}/$relative');
}

void main() {
  test('kitVersion equals Specs/kit/VERSION', () {
    final written = repoFile('Specs/kit/VERSION').readAsStringSync().trim();
    expect(kitVersion, written);
  });

  test('EventType names match events.schema.json eventType enum', () {
    final schema = jsonDecode(
            repoFile('Specs/schemas/events.schema.json').readAsStringSync())
        as Map<String, Object?>;
    final defs = schema[r'$defs']! as Map<String, Object?>;
    final eventTypeDef = defs['eventType']! as Map<String, Object?>;
    final names = (eventTypeDef['enum']! as List<Object?>).cast<String>();
    expect(EventType.values.map((e) => e.schemaName).toList(), names);
    for (final name in names) {
      expect(EventTypeName.parse(name).schemaName, name);
    }
  });

  test('every schema event name has a payload definition', () {
    final schema = jsonDecode(
            repoFile('Specs/schemas/events.schema.json').readAsStringSync())
        as Map<String, Object?>;
    final defs = schema[r'$defs']! as Map<String, Object?>;
    for (final e in EventType.values) {
      expect(defs.containsKey(e.schemaName), isTrue, reason: e.schemaName);
    }
  });
}
