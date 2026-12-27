/// Small JSON helpers shared by the ledger and summaries.
library;

import 'dart:convert';

/// Decodes [text] as a JSON object. Throws [FormatException] if it is not one.
Map<String, Object?> jsonDecodeMap(String text) {
  final value = jsonDecode(text);
  if (value is Map<String, Object?>) return value;
  throw FormatException('expected a JSON object', text);
}
