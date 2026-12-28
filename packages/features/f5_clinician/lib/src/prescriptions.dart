/// Received prescriptions: verification, storage and the `prescription`
/// capability F5 provides in place of the Core default (requirements C1,
/// C5, C6, S7).
///
/// A document is kept only if it is a clinician prescription whose Ed25519
/// signature verifies against the key the parent paired with. The Core
/// verifies again before it changes the dose; this layer is what makes the
/// parent-facing summary trustworthy and keeps unsigned documents out of
/// the device altogether.
library;

import 'dart:async';
import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

import 'device_key.dart';

/// Why a pulled prescription was refused.
enum PrescriptionRefusal {
  /// Not a well-formed prescription object with the fields F5 needs.
  malformed,

  /// `source` is not `clinician`, or `signedBy` or `signature` is missing.
  notClinicianSigned,

  /// `signedBy` is not the paired clinician's key.
  unknownSigner,

  /// The signature did not verify.
  badSignature,

  /// Already stored.
  duplicate,
}

/// The fields F5 needs from a document, checked before storing.
const List<String> _requiredFields = <String>[
  'id',
  'childId',
  'source',
  'validFrom',
  'dailyMinutes',
  'daysPerWeek',
  'courseWeeks',
  'followUps',
  'clinicianLocked',
];

/// The bytes a prescription's signature covers: canonical JSON of the
/// document without `signature`.
List<int> prescriptionSignedBytes(Map<String, Object?> document) {
  final copy = Map<String, Object?>.of(document)..remove('signature');
  return utf8.encode(canonicalJson(copy));
}

/// Builds the summary features see from a stored document.
PrescriptionSummary summaryOfDocument(Map<String, Object?> d) =>
    PrescriptionSummary(
      id: d['id']! as String,
      childId: d['childId']! as String,
      source: d['source']! as String,
      validFrom: d['validFrom']! as String,
      validTo: d['validTo'] as String?,
      dailyMinutes: d['dailyMinutes']! as int,
      daysPerWeek: d['daysPerWeek']! as int,
      courseWeeks: d['courseWeeks']! as int,
      followUps: (d['followUps']! as List).cast<String>(),
      followUpGraceDays: (d['followUpGraceDays'] as int?) ?? 14,
      clinicianLocked: d['clinicianLocked']! as bool,
    );

/// Store of verified clinician prescriptions (`rx.ids`, `rx.<id>`,
/// `rx.ack.<id>`) and the capability over them.
final class ReceivedPrescriptions
    implements PrescriptionProvider, PrescriptionSource {
  /// Creates the store for the child [childId]; [today] gives the date the
  /// summary is chosen for; [trustedKey] returns the paired clinician's
  /// public key for a key id, or null.
  ReceivedPrescriptions(
    this.store, {
    required this.today,
    required this.trustedKey,
  });

  /// Storage.
  final FeatureStore store;

  /// `YYYY-MM-DD` today.
  final String Function() today;

  /// The paired clinician's key lookup.
  final Future<List<int>?> Function(String keyId) trustedKey;

  final StreamController<PrescriptionSummary> _changes =
      StreamController<PrescriptionSummary>.broadcast();

  List<Map<String, Object?>> _docs = <Map<String, Object?>>[];
  bool _loaded = false;

  /// Reads the stored documents once.
  Future<void> load() async {
    if (_loaded) return;
    final ids = (await store.get('rx.ids'))?.split(',') ?? const <String>[];
    final docs = <Map<String, Object?>>[];
    for (final id in ids.where((s) => s.isNotEmpty)) {
      final text = await store.get('rx.$id');
      if (text != null) {
        docs.add((jsonDecode(text) as Map).cast<String, Object?>());
      }
    }
    _docs = docs;
    _loaded = true;
  }

  /// All stored documents, in the order received.
  List<Map<String, Object?>> get documents => List.unmodifiable(_docs);

  /// The document in force for [date]: the latest `validFrom` on or before
  /// it whose `validTo` is absent or on or after it. Same rule as the
  /// Core's store.
  Map<String, Object?>? inForce(String date) {
    Map<String, Object?>? best;
    for (final d in _docs) {
      final from = d['validFrom']! as String;
      final to = d['validTo'] as String?;
      if (from.compareTo(date) > 0) continue;
      if (to != null && to.compareTo(date) < 0) continue;
      if (best == null || from.compareTo(best['validFrom']! as String) >= 0) {
        best = d;
      }
    }
    return best;
  }

  /// Verifies and stores [doc]. Returns null when stored (and emits a
  /// change if it is now the one in force), else the refusal.
  Future<PrescriptionRefusal?> receive(Map<String, Object?> doc) async {
    await load();
    for (final f in _requiredFields) {
      if (!doc.containsKey(f)) return PrescriptionRefusal.malformed;
    }
    if (doc['id'] is! String ||
        doc['followUps'] is! List ||
        doc['dailyMinutes'] is! int) {
      return PrescriptionRefusal.malformed;
    }
    final signedBy = doc['signedBy'];
    final signature = doc['signature'];
    if (doc['source'] != 'clinician' ||
        signedBy is! String ||
        signature is! String) {
      return PrescriptionRefusal.notClinicianSigned;
    }
    final key = await trustedKey(signedBy);
    if (key == null) return PrescriptionRefusal.unknownSigner;
    if (!await verifyEd25519(prescriptionSignedBytes(doc), signature, key)) {
      return PrescriptionRefusal.badSignature;
    }
    final id = doc['id']! as String;
    if (_docs.any((d) => d['id'] == id)) return PrescriptionRefusal.duplicate;
    _docs.add(doc);
    await store.set('rx.$id', jsonEncode(doc));
    await store.set('rx.ids', _docs.map((d) => d['id']! as String).join(','));
    final now = inForce(today());
    if (now != null && now['id'] == id) {
      _changes.add(summaryOfDocument(now));
    }
    return null;
  }

  @override
  PrescriptionSummary? get current {
    final d = inForce(today());
    return d == null ? null : summaryOfDocument(d);
  }

  @override
  Stream<PrescriptionSummary> get changes => _changes.stream;

  @override
  Future<void> acknowledge(String id) => store.set('rx.ack.$id', today());

  /// True once the parent acknowledged [id].
  Future<bool> isAcknowledged(String id) async =>
      await store.get('rx.ack.$id') != null;

  @override
  Future<Map<String, Object?>?> document(String id) async {
    await load();
    for (final d in _docs) {
      if (d['id'] == id) return Map<String, Object?>.of(d);
    }
    return null;
  }

  @override
  Future<List<int>?> publicKeyFor(String keyId) => trustedKey(keyId);

  /// Releases the change stream.
  Future<void> dispose() => _changes.close();
}
