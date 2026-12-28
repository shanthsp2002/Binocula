/// The portal side of `LEDGER_HASHING.md`: the verifier the test portal
/// uses must reproduce the spec's example chain byte for byte, and must
/// catch the tampering it exists to catch.
library;

import 'dart:convert';
import 'dart:io';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late Map<String, Object?> example;
  setUpAll(() {
    example = (jsonDecode(
            File('${repoRoot().path}/Specs/schemas/examples/ledger_chain.json')
                .readAsStringSync()) as Map)
        .cast<String, Object?>();
  });

  test('reproduces the example chain', () {
    final fp = example['installKeyFingerprint']! as String;
    expect(genesisHash(fp), example['genesisHash']);
    final rows = (example['rows']! as List).cast<Map<String, Object?>>();
    expect(verifyChain(rows, genesisHash(fp)), isNull);
    var prev = genesisHash(fp);
    for (final r in rows) {
      final h = rowHash(
        prevHash: prev,
        seq: r['seq']! as int,
        sessionId: r['sessionId'] as String?,
        tsMono: r['tsMono']! as int,
        type: r['type']! as String,
        canonicalPayload: canonicalJson(r['payload']),
      );
      expect(h, r['hash']);
      prev = h;
    }
  });

  test('a changed payload, a changed tsMono and a dropped row all fail', () {
    final fp = example['installKeyFingerprint']! as String;
    final rows = (example['rows']! as List)
        .map((r) => Map<String, Object?>.of(r as Map<String, Object?>))
        .toList();
    final tampered = Map<String, Object?>.of(rows[1]);
    tampered['payload'] = <String, Object?>{
      ...tampered['payload']! as Map<String, Object?>,
      'x': 1
    };
    expect(verifyChain([rows[0], tampered, rows[2]], genesisHash(fp)), 2);
    final retimed = Map<String, Object?>.of(rows[0])..['tsMono'] = 1;
    expect(verifyChain([retimed, rows[1], rows[2]], genesisHash(fp)), 1);
    expect(verifyChain([rows[0], rows[2]], genesisHash(fp)), 3);
    // Wrong install: genesis differs.
    expect(verifyChain(rows, genesisHash('00')), 1);
  });

  test('tsWall is not part of the hash', () {
    final fp = example['installKeyFingerprint']! as String;
    final rows = (example['rows']! as List)
        .map((r) => Map<String, Object?>.of(r as Map<String, Object?>))
        .toList();
    rows[0]['tsWall'] = '1999-01-01T00:00:00.000Z';
    expect(verifyChain(rows, genesisHash(fp)), isNull);
  });
}
