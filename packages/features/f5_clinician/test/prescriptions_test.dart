/// Verification and storage of clinician prescriptions.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late FakePortal portal;
  late MemoryStore store;
  late ReceivedPrescriptions rx;
  var today = '2027-01-12';

  setUp(() async {
    portal = FakePortal();
    await portal.init();
    store = MemoryStore();
    rx = ReceivedPrescriptions(
      store,
      today: () => today,
      trustedKey: (id) async => id == portal.clinicianKeyId
          ? base64Decode(portal.clinicianPublicKeyBase64)
          : null,
    );
  });

  test(
      'a signed prescription from the paired clinician is stored and is in force',
      () async {
    final signed = await portal.sign(exampleRx());
    expect(validateDocument('prescription.schema.json', signed), isEmpty);
    final changes = <PrescriptionSummary>[];
    rx.changes.listen(changes.add);
    expect(await rx.receive(signed), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(changes.single.id, signed['id']);
    expect(rx.current!.dailyMinutes, 60);
    expect(rx.current!.source, 'clinician');
    expect(rx.current!.followUps, ['2027-02-07', '2027-04-04']);
    expect((await rx.document(signed['id']! as String))!['signature'],
        signed['signature']);
    // A fresh instance reads it back from the store.
    final again = ReceivedPrescriptions(store,
        today: () => today, trustedKey: rx.trustedKey);
    await again.load();
    expect(again.current!.id, signed['id']);
  });

  test('tampering, an unknown signer and an unsigned document are refused',
      () async {
    final signed = await portal.sign(exampleRx());
    final tampered = Map<String, Object?>.of(signed)..['dailyMinutes'] = 120;
    expect(await rx.receive(tampered), PrescriptionRefusal.badSignature);
    final otherKey = Map<String, Object?>.of(signed)..['signedBy'] = 'someone';
    expect(await rx.receive(otherKey), PrescriptionRefusal.unknownSigner);
    final unsigned = exampleRx()..['source'] = 'clinician';
    expect(await rx.receive(unsigned), PrescriptionRefusal.notClinicianSigned);
    final local = Map<String, Object?>.of(signed)..['source'] = 'local';
    expect(await rx.receive(local), PrescriptionRefusal.notClinicianSigned);
    final broken = Map<String, Object?>.of(signed)..remove('dailyMinutes');
    expect(await rx.receive(broken), PrescriptionRefusal.malformed);
    final badSig = Map<String, Object?>.of(signed)
      ..['signature'] = 'not base64!';
    expect(await rx.receive(badSig), PrescriptionRefusal.badSignature);
    expect(rx.current, isNull);
    expect(store.values.keys.where((k) => k.startsWith('rx.')), isEmpty);
  });

  test('the latest valid prescription wins; a duplicate is ignored', () async {
    final first = await portal.sign(exampleRx());
    final second = await portal.sign(exampleRx(
        id: '7a2d1d3e-0000-4000-8000-00000000aaac',
        validFrom: '2027-02-01',
        dailyMinutes: 45));
    expect(await rx.receive(first), isNull);
    expect(await rx.receive(second), isNull);
    expect(await rx.receive(first), PrescriptionRefusal.duplicate);
    expect(rx.current!.dailyMinutes, 60, reason: 'second not yet valid');
    today = '2027-02-01';
    expect(rx.current!.dailyMinutes, 45);
    expect(rx.documents.length, 2);
    await rx.acknowledge(second['id']! as String);
    expect(await rx.isAcknowledged(second['id']! as String), isTrue);
    expect(await rx.isAcknowledged(first['id']! as String), isFalse);
  });
}
