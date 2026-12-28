/// Canonical JSON for ledger hashing (`Specs/schemas/LEDGER_HASHING.md`).
///
/// The function itself lives in the Kit (`package:binocula_kit`,
/// `canonicalJson`) since F5 signs what it sends with the same bytes; the
/// Core re-exports it so ledger code and tests keep one import. The example
/// chain test proves the bytes against the Python reference.
///
/// Rule for implementers: the ledger stores the canonical text it hashed, so a
/// verifier hashes the stored text and never needs to re-encode.
library;

export 'package:binocula_kit/binocula_kit.dart' show canonicalJson;
