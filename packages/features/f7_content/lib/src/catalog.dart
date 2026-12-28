/// The licensed catalogue: a signed JSON document fetched from the content
/// service, verified against pinned publisher keys, cached on the device
/// and refused whole if anything is wrong (requirement D8; threat: a
/// tampered catalogue could put unsuitable video in front of a child).
///
/// Document shape (`catalog.schemaVersion` 1):
/// ```json
/// {"schemaVersion": 1, "catalogId": "...", "publishedAt": "...",
///  "keyId": "pub-2027", "items": [ {ContentItem..., "validFrom", "validUntil"} ],
///  "signature": "<base64 Ed25519 over canonical JSON without signature>"}
/// ```
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:cryptography/cryptography.dart';

/// The id every catalogue item carries as its source.
const String f7SourceId = 'f7_content';

/// Why a catalogue was refused.
enum CatalogRefusal {
  /// Not a JSON object of the expected shape.
  malformed,

  /// `schemaVersion` is not one this feature reads.
  unsupportedVersion,

  /// `keyId` is not a pinned publisher key.
  unknownKey,

  /// The signature did not verify.
  badSignature,

  /// Older than, or the same as, the one already held.
  stale,
}

/// One licensed item with its licence window.
final class LicensedItem {
  /// Creates a licensed item.
  const LicensedItem(
      {required this.item, required this.validFrom, required this.validUntil});

  /// Parses an entry of `items`.
  factory LicensedItem.fromJson(Map<String, Object?> j) => LicensedItem(
        item: ContentItem.fromJson(<String, Object?>{
          ...j,
          'sourceId': f7SourceId,
        }),
        validFrom: j['validFrom'] as String?,
        validUntil: j['validUntil'] as String?,
      );

  /// The item.
  final ContentItem item;

  /// ISO 8601 start of the licence, or null for no start.
  final String? validFrom;

  /// ISO 8601 end of the licence (exclusive), or null for open-ended.
  final String? validUntil;

  /// True when the licence covers [now].
  bool licensedAt(DateTime now) {
    if (validFrom != null && now.isBefore(DateTime.parse(validFrom!))) {
      return false;
    }
    if (validUntil != null && !now.isBefore(DateTime.parse(validUntil!))) {
      return false;
    }
    return true;
  }

  /// JSON form (as in the document).
  Map<String, Object?> toJson() => <String, Object?>{
        ...item.toJson()..remove('sourceId'),
        if (validFrom != null) 'validFrom': validFrom,
        if (validUntil != null) 'validUntil': validUntil,
      };
}

/// A parsed, verified catalogue.
final class Catalog {
  /// Creates a catalogue.
  const Catalog({
    required this.catalogId,
    required this.publishedAt,
    required this.keyId,
    required this.items,
  });

  /// Parses a verified document (see [CatalogVerifier]).
  factory Catalog.fromJson(Map<String, Object?> j) => Catalog(
        catalogId: j['catalogId']! as String,
        publishedAt: j['publishedAt']! as String,
        keyId: j['keyId']! as String,
        items: (j['items']! as List)
            .map((e) =>
                LicensedItem.fromJson((e as Map).cast<String, Object?>()))
            .toList(),
      );

  /// Which catalogue.
  final String catalogId;

  /// When it was published (ISO 8601); newer replaces older.
  final String publishedAt;

  /// The publisher key that signed it.
  final String keyId;

  /// Every item.
  final List<LicensedItem> items;

  /// Items licensed at [now].
  List<ContentItem> licensedAt(DateTime now) =>
      items.where((i) => i.licensedAt(now)).map((i) => i.item).toList();

  /// The licensed item with [id] at [now], or null.
  LicensedItem? byId(String id) =>
      items.where((i) => i.item.id == id).firstOrNull;
}

/// Verifies catalogue documents against pinned publisher keys.
final class CatalogVerifier {
  /// Creates a verifier; [publisherKeys] maps key id to a 32-byte Ed25519
  /// public key.
  const CatalogVerifier(this.publisherKeys);

  /// Pinned keys.
  final Map<String, List<int>> publisherKeys;

  /// The one schema version read.
  static const int schemaVersion = 1;

  /// Parses and verifies [doc]. Returns the catalogue, or a refusal.
  Future<(Catalog?, CatalogRefusal?)> verify(Object? doc) async {
    if (doc is! Map) return (null, CatalogRefusal.malformed);
    final j = doc.cast<String, Object?>();
    if (j['schemaVersion'] != schemaVersion) {
      return (null, CatalogRefusal.unsupportedVersion);
    }
    final keyId = j['keyId'];
    final signature = j['signature'];
    if (keyId is! String || signature is! String || j['items'] is! List) {
      return (null, CatalogRefusal.malformed);
    }
    final key = publisherKeys[keyId];
    if (key == null) return (null, CatalogRefusal.unknownKey);
    final unsigned = Map<String, Object?>.of(j)..remove('signature');
    final ok = await verifyEd25519(
        utf8.encode(canonicalJson(unsigned)), signature, key);
    if (!ok) return (null, CatalogRefusal.badSignature);
    try {
      return (Catalog.fromJson(j), null);
    } on Object {
      return (null, CatalogRefusal.malformed);
    }
  }
}

/// Verifies an Ed25519 [signature] (base64) over [bytes] with a 32-byte
/// [publicKey]. False on any malformed input.
Future<bool> verifyEd25519(
    List<int> bytes, String signature, List<int> publicKey) async {
  if (publicKey.length != 32) return false;
  final List<int> sig;
  try {
    sig = base64Decode(signature);
  } on FormatException {
    return false;
  }
  if (sig.length != 64) return false;
  return Ed25519().verify(bytes,
      signature: Signature(sig,
          publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519)));
}

/// What a fetch returned.
final class CatalogFetch {
  /// Creates a fetch result.
  const CatalogFetch({required this.document, required this.etag});

  /// The raw JSON document.
  final Object? document;

  /// Opaque version tag the service gave, sent back next time.
  final String? etag;
}

/// The content service as F7 sees it. The app provides an HTTPS
/// implementation; tests provide a fake. `fetch` returns null when the
/// service says nothing changed since [etag].
abstract interface class CatalogTransport {
  /// Fetches the catalogue, or null when unchanged since [etag].
  Future<CatalogFetch?> fetch({String? etag});
}
