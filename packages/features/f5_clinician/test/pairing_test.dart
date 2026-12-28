/// Pairing codes, the pairing record and consent.
library;

import 'package:f5_clinician/f5_clinician.dart';
import 'package:test/test.dart';

void main() {
  group('PairingCode', () {
    test('accepts a valid code however it is typed', () {
      final code = PairingCode.fromBody('ABCD123');
      final check = PairingCode.checkCharacter('ABCD123');
      expect(code.normalized, 'ABCD123$check');
      expect(code.display, 'ABCD-123$check');
      for (final typed in [
        'ABCD123$check',
        'abcd-123${check.toLowerCase()}',
        ' abcd 123 $check ',
        'ABCD-123$check',
      ]) {
        expect(PairingCode.parse(typed)?.normalized, code.normalized,
            reason: typed);
      }
    });

    test('maps O to 0 and I and L to 1', () {
      final code = PairingCode.fromBody('0A1B2C3');
      final typed = code.normalized
          .replaceFirst('0', 'O')
          .replaceFirst('1', 'I')
          .toLowerCase();
      expect(PairingCode.parse(typed)?.normalized, code.normalized);
      final l = code.normalized.replaceFirst('1', 'L');
      expect(PairingCode.parse(l)?.normalized, code.normalized);
    });

    test('rejects a wrong check character, a swap and bad lengths', () {
      final code = PairingCode.fromBody('ABCD123');
      final n = code.normalized;
      // Every single-character change is caught.
      for (var i = 0; i < n.length; i++) {
        for (final ch in pairingAlphabet.split('')) {
          if (ch == n[i]) continue;
          final changed = n.substring(0, i) + ch + n.substring(i + 1);
          expect(PairingCode.parse(changed), isNull, reason: changed);
        }
      }
      // Adjacent swaps are caught.
      for (var i = 0; i + 1 < n.length; i++) {
        if (n[i] == n[i + 1]) continue;
        final swapped =
            n.substring(0, i) + n[i + 1] + n[i] + n.substring(i + 2);
        expect(PairingCode.parse(swapped), isNull, reason: swapped);
      }
      expect(PairingCode.parse('ABCD12'), isNull);
      expect(PairingCode.parse('${n}A'), isNull);
      expect(
          PairingCode.parse('ABCU123${PairingCode.checkCharacter('ABCD123')}'),
          isNull);
      expect(() => PairingCode.fromBody('ABC'), throwsArgumentError);
      expect(() => PairingCode.fromBody('ABCU123'), throwsArgumentError);
    });
  });

  group('records', () {
    test('pairing record round-trips', () {
      const r = PairingRecord(
        pairingId: 'pair_1',
        clinicianKeyId: 'clin_key_01',
        clinicianPublicKey: 'AAAA',
        clinicianDisplayName: 'Dr Rao',
        deviceKeyId: 'dev_1',
        pairedAt: '2027-01-12T16:00:00.000Z',
      );
      expect(PairingRecord.fromJson(r.toJson()).toJson(), r.toJson());
    });

    test(
        'consent is active only on the current wording, unrevoked, ledger shared',
        () {
      const ok = ConsentRecord(
          textVersion: consentTextVersion,
          grantedAt: 't',
          shareLedger: true,
          shareDailySummaries: false);
      expect(ok.active, isTrue);
      expect(ok.revoke('t2').active, isFalse);
      expect(ok.revoke('t2').revokedAt, 't2');
      expect(
          const ConsentRecord(
                  textVersion: consentTextVersion - 1,
                  grantedAt: 't',
                  shareLedger: true,
                  shareDailySummaries: true)
              .active,
          isFalse);
      expect(
          const ConsentRecord(
                  textVersion: consentTextVersion,
                  grantedAt: 't',
                  shareLedger: false,
                  shareDailySummaries: true)
              .active,
          isFalse);
      expect(ConsentRecord.fromJson(ok.revoke('t2').toJson()).revokedAt, 't2');
    });
  });
}
