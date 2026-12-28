/// Accepts clinician prescriptions from the feature that provides the
/// `prescription` capability (F5), and only those that verify
/// (requirements C1, S7; KIT-1.0.md section 6).
///
/// When a feature publishes `PrescriptionUpdated`, the intake asks the
/// provider for the full document, validates it against
/// `prescription.schema.json`, requires `source` clinician with `signedBy`
/// and `signature`, verifies the Ed25519 signature against the key the
/// provider says belongs to `signedBy`, and only then stores it. Anything
/// else is logged and dropped: the dose cannot be changed by an unsigned
/// document, whoever sends it.
library;

import 'package:binocula_kit/binocula_kit.dart';

import '../kernel/event_bus.dart';
import '../kernel/event_validator.dart';
import '../kernel/kernel.dart';
import '../security/signatures.dart';
import 'prescription.dart';
import 'prescription_store.dart';

/// Why a document was refused.
enum IntakeRefusal {
  /// The provider is not a [PrescriptionSource] or had no such document.
  noDocument,

  /// Schema validation failed.
  invalidDocument,

  /// Source is not `clinician`, or `signedBy` or `signature` is missing.
  notClinicianSigned,

  /// The signer's key is not one the parent paired with.
  unknownSigner,

  /// The signature did not verify.
  badSignature,

  /// The document's child is not the active child.
  wrongChild,
}

/// Outcome of one intake.
final class IntakeResult {
  /// Creates a result.
  const IntakeResult(this.prescriptionId, this.refusal);

  /// The id in the event.
  final String prescriptionId;

  /// Null when stored.
  final IntakeRefusal? refusal;

  /// True when stored.
  bool get accepted => refusal == null;
}

/// Listens on the Kernel and stores verified clinician prescriptions.
final class PrescriptionIntake {
  /// Creates an intake for [childId] writing to [store]. [validator] must
  /// hold `prescription.schema.json`.
  PrescriptionIntake(this.kernel, this.store,
      {required this.childId, required this.validator});

  /// The Kernel.
  final Kernel kernel;

  /// Storage.
  final PrescriptionStore store;

  /// The active child.
  final String childId;

  /// Schema validation.
  final SpecSchemaValidator validator;

  /// Outcomes so far, newest last (for tests and the clinician view).
  final List<IntakeResult> results = <IntakeResult>[];

  Future<void> _pending = Future<void>.value();

  /// Starts listening.
  void attach() => kernel.addCoreListener(_onEvent);

  /// Completes when every event seen so far has been processed.
  Future<void> settle() => _pending;

  void _onEvent(BusEvent event) {
    if (event.type != EventType.prescriptionUpdated || event.source == 'core') {
      return;
    }
    final id = event.payload['prescriptionId']! as String;
    _pending = _pending.then((_) => _intake(id, event.source));
  }

  Future<void> _intake(String id, String source) async {
    final refusal = await _try(id);
    results.add(IntakeResult(id, refusal));
    final log = KernelLogger('core.prescriptionIntake', kernel.logSink);
    if (refusal == null) {
      log.info('clinician prescription stored',
          fields: <String, Object?>{'id': id, 'from': source});
    } else {
      log.warn('clinician prescription refused', fields: <String, Object?>{
        'id': id,
        'from': source,
        'reason': refusal.name
      });
    }
  }

  Future<IntakeRefusal?> _try(String id) async {
    final provider =
        kernel.capabilities.resolve<Object>(Capability.prescription);
    if (provider is! PrescriptionSource) {
      return IntakeRefusal.noDocument;
    }
    final doc = await provider.document(id);
    if (doc == null) {
      return IntakeRefusal.noDocument;
    }
    if (validator
        .validateDocument('prescription.schema.json', doc)
        .isNotEmpty) {
      return IntakeRefusal.invalidDocument;
    }
    final signedBy = doc['signedBy'];
    if (doc['source'] != 'clinician' ||
        signedBy is! String ||
        doc['signature'] is! String) {
      return IntakeRefusal.notClinicianSigned;
    }
    if (doc['childId'] != childId) {
      return IntakeRefusal.wrongChild;
    }
    final key = await provider.publicKeyFor(signedBy);
    if (key == null) {
      return IntakeRefusal.unknownSigner;
    }
    if (!await verifyDocumentSignature(doc, key)) {
      return IntakeRefusal.badSignature;
    }
    store.save(Prescription.fromJson(doc));
    return null;
  }
}
