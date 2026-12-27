/// Canonical JSON for ledger hashing (`Specs/schemas/LEDGER_HASHING.md`).
///
/// The hash of a ledger row covers `canonicalJson(payload)`: object keys
/// sorted by UTF-16 code units, no whitespace, integers without a decimal
/// point, doubles in Dart's shortest round-trip form, strings with minimal
/// escaping. This matches the Python reference (`json.dumps(sort_keys=True,
/// separators=(",", ":"), ensure_ascii=False)`) on every value Binocula
/// produces; the example chain test proves it.
///
/// Rule for implementers: the ledger stores the canonical text it hashed, so a
/// verifier hashes the stored text and never needs to re-encode. Re-encoding
/// a parsed payload is also stable because `35.0` parses to a double and
/// encodes back to `35.0`.
library;

import 'dart:convert';

/// Serialises [value] (a JSON-compatible tree of maps, lists, strings,
/// numbers, booleans and null) canonically.
String canonicalJson(Object? value) {
  final buffer = StringBuffer();
  _write(buffer, value);
  return buffer.toString();
}

void _write(StringBuffer out, Object? value) {
  switch (value) {
    case null:
      out.write('null');
    case final bool b:
      out.write(b ? 'true' : 'false');
    case final int i:
      out.write(i.toString());
    case final double d:
      if (d.isNaN || d.isInfinite) {
        throw ArgumentError.value(d, 'value', 'NaN and infinity are not JSON');
      }
      out.write(d.toString());
    case final String s:
      out.write(jsonEncode(s));
    case final List<Object?> list:
      out.write('[');
      for (var i = 0; i < list.length; i++) {
        if (i > 0) out.write(',');
        _write(out, list[i]);
      }
      out.write(']');
    case final Map<Object?, Object?> map:
      final keys = map.keys.map((k) => k as String).toList()..sort();
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out.write(jsonEncode(keys[i]));
        out.write(':');
        _write(out, map[keys[i]]);
      }
      out.write('}');
    default:
      throw ArgumentError.value(value, 'value', 'not a JSON value');
  }
}
