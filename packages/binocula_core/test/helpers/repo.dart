/// Test helpers: locating the repository and validating JSON against the
/// specification schemas in `Specs/schemas`.
///
/// Every Core type's JSON output is validated against its schema in tests,
/// which is how the design's "validated on encode and decode in tests" rule
/// (section 7) is kept.
library;

import 'dart:convert';
import 'dart:io';

import 'package:json_schema/json_schema.dart';

/// The repository root, found by walking up from the current directory
/// until a `Specs` folder appears.
Directory repoRoot() {
  var dir = Directory.current;
  while (!Directory('${dir.path}/Specs').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
          'repository root not found from ${Directory.current.path}');
    }
    dir = parent;
  }
  return dir;
}

/// A file under the repository root.
File repoFile(String relative) => File('${repoRoot().path}/$relative');

/// Reads and decodes a JSON object file under the repository root.
Map<String, Object?> readJson(String relative) =>
    jsonDecode(repoFile(relative).readAsStringSync()) as Map<String, Object?>;

/// Loads the specification schemas once, resolving cross-file `$ref`s by
/// file name under `Specs/schemas`.
final class SpecSchemas {
  SpecSchemas._();

  static SpecSchemas? _instance;
  final Map<String, JsonSchema> _cache = <String, JsonSchema>{};
  late final Map<String, Map<String, Object?>> _raw = _loadRaw();

  /// The shared instance.
  static SpecSchemas get instance => _instance ??= SpecSchemas._();

  static Map<String, Map<String, Object?>> _loadRaw() {
    final dir = Directory('${repoRoot().path}/Specs/schemas');
    final out = <String, Map<String, Object?>>{};
    for (final f in dir.listSync().whereType<File>()) {
      if (f.path.endsWith('.schema.json')) {
        final name = f.uri.pathSegments.last;
        out[name] = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      }
    }
    return out;
  }

  /// The schema for [fileName], e.g. `session.schema.json`.
  JsonSchema schema(String fileName) => _cache.putIfAbsent(fileName, () {
        final raw = _raw[fileName];
        if (raw == null) {
          throw ArgumentError.value(fileName, 'fileName', 'no such schema');
        }
        return JsonSchema.create(
          raw,
          refProvider: RefProvider.sync((ref) {
            final name = Uri.parse(ref).pathSegments.last;
            return _raw[name];
          }),
        );
      });

  /// Validates [data] against the schema [fileName]; returns the error
  /// messages (empty means valid).
  List<String> validate(String fileName, Object? data) {
    final result = schema(fileName).validate(data);
    return result.errors.map((e) => '${e.instancePath}: ${e.message}').toList();
  }

  /// Validates an event payload against `events.schema.json#/$defs/<name>`.
  List<String> validateEventPayload(String schemaName, Object? payload) {
    final result = schema('events.schema.json')
        .resolvePath(Uri.parse('#/\$defs/$schemaName'))
        .validate(payload);
    return result.errors.map((e) => '${e.instancePath}: ${e.message}').toList();
  }
}
