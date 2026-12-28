/// Catalogue parsing, verification and licence windows.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f7_content/f7_content.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late Publisher pub;
  late CatalogVerifier verifier;

  setUpAll(() async {
    pub = await Publisher.create('pub-2027');
    verifier = CatalogVerifier({pub.keyId: pub.publicKey});
  });

  test('a signed document verifies and parses', () async {
    final doc = await pub
        .sign(pub.document(publishedAt: '2027-01-10T00:00:00Z', items: [
      entry('ep_1', title: 'Bath time', tags: ['bath'], series: 'Puddle'),
      entry('ep_2', minutes: 22, band: AgeBand.years5to7, drm: DrmScheme.none),
    ]));
    final (c, refusal) = await verifier.verify(doc);
    expect(refusal, isNull);
    expect(c!.items, hasLength(2));
    expect(c.items.first.item.sourceId, f7SourceId);
    expect(c.items.first.item.locator.drm, DrmScheme.widevine);
    expect(c.items.first.item.locator.licenseUri, isNotNull);
    expect(c.items[1].item.durationMinutes, 22);
    expect(c.items[1].item.locator.licenseUri, isNull);
    expect(c.byId('ep_2')!.item.ageBand, AgeBand.years5to7);
    expect(c.byId('nope'), isNull);
  });

  test('tampering, a wrong key, a bad version or a malformed body refuse',
      () async {
    final doc = await pub.sign(pub
        .document(publishedAt: '2027-01-10T00:00:00Z', items: [entry('ep_1')]));
    final tampered = Map<String, Object?>.of(doc)
      ..['items'] = [entry('ep_1', title: 'Something else')];
    expect((await verifier.verify(tampered)).$2, CatalogRefusal.badSignature);
    final other = await Publisher.create('pub-2027', seed: 9);
    final forged = await other.sign(pub
        .document(publishedAt: '2027-01-10T00:00:00Z', items: [entry('ep_1')]));
    expect((await verifier.verify(forged)).$2, CatalogRefusal.badSignature);
    final unknown = await pub.sign({
      ...pub.document(publishedAt: '2027-01-10T00:00:00Z', items: []),
      'keyId': 'pub-old'
    });
    expect((await verifier.verify(unknown)).$2, CatalogRefusal.unknownKey);
    expect((await verifier.verify({...doc, 'schemaVersion': 2})).$2,
        CatalogRefusal.unsupportedVersion);
    expect((await verifier.verify('nonsense')).$2, CatalogRefusal.malformed);
    expect((await verifier.verify({...doc, 'signature': '!!'})).$2,
        CatalogRefusal.badSignature);
    final badItem = await pub
        .sign(pub.document(publishedAt: '2027-01-10T00:00:00Z', items: [
      {'id': 'x'}
    ]));
    expect((await verifier.verify(badItem)).$2, CatalogRefusal.malformed);
  });

  test('licence windows', () {
    final li = LicensedItem.fromJson(entry('ep_1',
        validFrom: '2027-01-01T00:00:00Z', validUntil: '2027-02-01T00:00:00Z'));
    expect(li.licensedAt(DateTime.utc(2026, 12, 31)), isFalse);
    expect(li.licensedAt(DateTime.utc(2027, 1, 1)), isTrue);
    expect(li.licensedAt(DateTime.utc(2027, 1, 31, 23, 59)), isTrue);
    expect(li.licensedAt(DateTime.utc(2027, 2, 1)), isFalse);
    final open = LicensedItem.fromJson(entry('ep_2'));
    expect(open.licensedAt(DateTime.utc(2030)), isTrue);
    expect(li.toJson()['validUntil'], '2027-02-01T00:00:00Z');
    expect(li.toJson().containsKey('sourceId'), isFalse);
  });
}
