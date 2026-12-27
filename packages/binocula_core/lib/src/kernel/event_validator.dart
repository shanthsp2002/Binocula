/// Validation of event payloads and manifests against the specification
/// schemas, for the Kernel.
///
/// The Core never reads the file system; the app hands it the schema
/// documents from its bundled `assets/specs` (kept in sync with
/// `Specs/schemas` by `tools/sync_app_assets.py`). Tests load the same files
/// straight from the repository. Validation runs in tests always and on the
/// device in debug builds and at feature boundaries; it is cheap at the
/// handful of events per second the bus carries.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:json_schema/json_schema.dart';

/// Validates payloads and manifests. Implementations return error strings;
/// an empty list means valid.
abstract interface class SchemaValidator {
  /// Errors for [payload] as the body of a [type] event.
  List<String> validateEvent(EventType type, Map<String, Object?> payload);

  /// Errors for a manifest JSON form.
  List<String> validateManifest(Map<String, Object?> manifest);
}

/// A validator that accepts everything. For release builds that prefer
/// speed, and for tests that are not about schemas.
final class PermissiveValidator implements SchemaValidator {
  /// Creates the validator.
  const PermissiveValidator();

  @override
  List<String> validateEvent(EventType type, Map<String, Object?> payload) =>
      const <String>[];

  @override
  List<String> validateManifest(Map<String, Object?> manifest) =>
      const <String>[];
}

/// A validator built from the specification schema documents.
final class SpecSchemaValidator implements SchemaValidator {
  /// Creates a validator from decoded schema documents keyed by file name
  /// (`events.schema.json`, `common.schema.json`,
  /// `feature_manifest.schema.json`, and whatever they reference).
  SpecSchemaValidator(Map<String, Map<String, Object?>> documents)
      : _raw = Map.unmodifiable(documents);

  final Map<String, Map<String, Object?>> _raw;
  final Map<String, JsonSchema> _cache = <String, JsonSchema>{};

  JsonSchema _schema(String fileName) => _cache.putIfAbsent(fileName, () {
        final raw = _raw[fileName];
        if (raw == null) {
          throw ArgumentError.value(fileName, 'fileName', 'schema not loaded');
        }
        return JsonSchema.create(
          raw,
          refProvider:
              RefProvider.sync((ref) => _raw[Uri.parse(ref).pathSegments.last]),
        );
      });

  static List<String> _errors(ValidationResults r) =>
      r.errors.map((e) => '${e.instancePath}: ${e.message}').toList();

  @override
  List<String> validateEvent(EventType type, Map<String, Object?> payload) =>
      _errors(_schema('events.schema.json')
          .resolvePath(Uri.parse('#/\$defs/${type.schemaName}'))
          .validate(payload));

  @override
  List<String> validateManifest(Map<String, Object?> manifest) =>
      _errors(_schema('feature_manifest.schema.json').validate(manifest));

  /// Validates [document] against the whole schema in [fileName] (for
  /// stored rows such as `safety_pause.schema.json`).
  List<String> validateDocument(
          String fileName, Map<String, Object?> document) =>
      _errors(_schema(fileName).validate(document));
}
