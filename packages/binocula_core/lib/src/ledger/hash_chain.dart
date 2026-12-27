/// The SHA-256 hash chain of the dose ledger (`LEDGER_HASHING.md`).
///
/// Pure functions only: no database, no clock. The ledger and the verifier
/// both call these, and the unit test reproduces
/// `Specs/schemas/examples/ledger_chain.json` byte for byte.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Prefix of the genesis hash input.
const String genesisPrefix = 'binocula-ledger-genesis:';

/// `prevHash` of the first row for an installation whose install key
/// fingerprint is [installKeyFingerprint] (lower-case hex SHA-256).
String genesisHash(String installKeyFingerprint) => sha256
    .convert(utf8.encode(genesisPrefix + installKeyFingerprint))
    .toString();

/// The canonical bytes hashed for one row, as text: the six fields joined
/// with `\n`, no trailing newline. Exposed for debugging and for the portal's
/// test vectors.
String hashInput({
  required String prevHash,
  required int seq,
  required String? sessionId,
  required int tsMono,
  required String type,
  required String canonicalPayload,
}) =>
    '$prevHash\n$seq\n${sessionId ?? 'null'}\n$tsMono\n$type\n$canonicalPayload';

/// SHA-256 of [hashInput] as 64 lower-case hex characters.
String rowHash({
  required String prevHash,
  required int seq,
  required String? sessionId,
  required int tsMono,
  required String type,
  required String canonicalPayload,
}) =>
    sha256
        .convert(utf8.encode(hashInput(
          prevHash: prevHash,
          seq: seq,
          sessionId: sessionId,
          tsMono: tsMono,
          type: type,
          canonicalPayload: canonicalPayload,
        )))
        .toString();
