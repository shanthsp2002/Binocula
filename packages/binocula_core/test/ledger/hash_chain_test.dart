/// Reproduces `Specs/schemas/examples/ledger_chain.json` exactly and checks
/// canonical JSON against the Python reference's conventions.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

void main() {
  test('canonical JSON sorts keys, drops whitespace, keeps number forms', () {
    expect(
        canonicalJson({
          'b': 1,
          'a': [true, null, 'x']
        }),
        '{"a":[true,null,"x"],"b":1}');
    expect(canonicalJson({'d': 35.0, 'i': 35, 'f': 103.76}),
        '{"d":35.0,"f":103.76,"i":35}');
    expect(canonicalJson({'s': 'quote " and \\ and \n and é'}),
        '{"s":"quote \\" and \\\\ and \\n and é"}');
    expect(canonicalJson({'B': 1, 'a': 2, 'A': 3}), '{"A":3,"B":1,"a":2}',
        reason: 'UTF-16 code unit order: upper case before lower case');
  });

  test('example chain is reproduced byte for byte', () {
    final chain = readJson('Specs/schemas/examples/ledger_chain.json');
    final fingerprint = chain['installKeyFingerprint'] as String;
    expect(genesisHash(fingerprint), chain['genesisHash']);
    var prev = genesisHash(fingerprint);
    for (final row
        in (chain['rows'] as List<Object?>).cast<Map<String, Object?>>()) {
      expect(row['prevHash'], prev);
      final computed = rowHash(
        prevHash: prev,
        seq: row['seq'] as int,
        sessionId: row['sessionId'] as String?,
        tsMono: row['tsMono'] as int,
        type: row['type'] as String,
        canonicalPayload: canonicalJson(row['payload']),
      );
      expect(computed, row['hash'], reason: 'row ${row['seq']}');
      prev = computed;
    }
  });
}
