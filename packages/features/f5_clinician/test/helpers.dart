/// Test doubles for F5: the Kit interfaces (store, clock, logger, registry,
/// context with scheduler, ledger export and secrets) and an in-memory
/// clinician portal that behaves like the real one: it verifies the ledger
/// chain by `LEDGER_HASHING.md`, checks device signatures, signs
/// prescriptions with a clinician key and hands out items by cursor.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:json_schema/json_schema.dart';

/// The child in `Specs/schemas/examples`.
const String childId = 'c0ffee00-0000-4000-8000-000000000001';

/// Walks up to the repository root (the directory holding `Specs`).
Directory repoRoot() {
  var dir = Directory.current;
  while (!Directory('${dir.path}/Specs').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('repository root not found');
    }
    dir = parent;
  }
  return dir;
}

/// In-memory [FeatureStore].
final class MemoryStore implements FeatureStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> get(String key) async => values[key];
  @override
  Future<void> set(String key, String value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
}

/// In-memory [KitSecretStore].
final class MemorySecrets implements KitSecretStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Settable [KitClock].
final class FixedClock implements KitClock {
  FixedClock(this.current);
  DateTime current;
  @override
  DateTime now() => current;
  @override
  int monotonicMs() => current.millisecondsSinceEpoch;
  void advance(Duration d) => current = current.add(d);
}

/// Collects log lines.
final class ListLogger implements KitLogger {
  final List<String> lines = <String>[];
  @override
  void info(String message, {Map<String, Object?>? fields}) =>
      lines.add('I $message ${fields ?? ''}');
  @override
  void warn(String message, {Map<String, Object?>? fields}) =>
      lines.add('W $message ${fields ?? ''}');
  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      lines.add('E $message $error');
}

/// Accepts everything, records requests.
final class FakeScheduler implements KitScheduler {
  final Map<String, ReminderRequest> reminders = <String, ReminderRequest>{};
  @override
  Future<ScheduleResult> scheduleDaily(ReminderRequest request) async {
    reminders[request.id] = request;
    return const ScheduleResult.accepted();
  }

  @override
  Future<void> cancel(String id) async => reminders.remove(id);
  @override
  Future<List<String>> scheduled() async => reminders.keys.toList();
}

/// Records subscriptions and provided capabilities; lets tests deliver
/// events to handlers.
final class FakeRegistry implements FeatureRegistry {
  final Map<Capability, Object> provided = <Capability, Object>{};
  final Map<EventType, List<void Function(KitEvent)>> handlers =
      <EventType, List<void Function(KitEvent)>>{};
  @override
  void on(EventType type, void Function(KitEvent event) handler) =>
      handlers.putIfAbsent(type, () => []).add(handler);
  @override
  StageHandle stage(StageId id) => throw UnsupportedError('no stages');
  @override
  void provide(Capability capability, Object implementation) =>
      provided[capability] = implementation;
  @override
  void provideAttention(Stream<AttentionSampleEvent> samples) =>
      throw UnsupportedError('not declared');
  @override
  void provideDistance(Stream<DistanceSample> samples) =>
      throw UnsupportedError('not declared');
  @override
  void addContentSource(ContentSource source) =>
      throw UnsupportedError('not declared');
  @override
  void addDisplayMode(DisplayModeEncoder encoder) =>
      throw UnsupportedError('not declared');

  /// Delivers [event] to every handler of its type.
  void deliver(KitEvent event) {
    for (final h in handlers[event.type] ?? const <void Function(KitEvent)>[]) {
      h(event);
    }
  }
}

/// A delivered event, as the Kernel's bus would hand it over.
final class Delivered extends KitEvent implements EventEnvelope {
  Delivered(super.type, this.payload,
      {required this.seq,
      required this.tsWall,
      this.sessionId,
      this.source = 'core'});
  @override
  final int seq;
  @override
  final String tsWall;
  @override
  final String? sessionId;
  @override
  final String source;
  @override
  final Map<String, Object?> payload;
  @override
  Map<String, Object?> toJson() => payload;
}

/// A ledger of fake rows, chained by the real rule so the portal can
/// verify them. Rows are `ledger_event.schema.json` objects.
final class FakeLedger implements LedgerExport {
  FakeLedger(this.installKeyFingerprint);
  final String installKeyFingerprint;
  final List<Map<String, Object?>> rows = <Map<String, Object?>>[];
  int reads = 0;

  /// Appends a row of [type] with [payload].
  void add(String type, Map<String, Object?> payload,
      {String? sessionId, int tsMono = 0}) {
    final seq = rows.length + 1;
    final prev = rows.isEmpty
        ? genesisHash(installKeyFingerprint)
        : rows.last['hash']! as String;
    final hash = rowHash(
        prevHash: prev,
        seq: seq,
        sessionId: sessionId,
        tsMono: tsMono,
        type: type,
        canonicalPayload: canonicalJson(payload));
    rows.add(<String, Object?>{
      'seq': seq,
      'sessionId': sessionId,
      'tsWall': '2027-01-12T16:00:00.000Z',
      'tsMono': tsMono,
      'type': type,
      'payload': payload,
      'prevHash': prev,
      'hash': hash,
      'source': 'core',
    });
  }

  /// Breaks row [seq]'s payload without fixing the hashes (tampering).
  void tamper(int seq) {
    final row = rows[seq - 1];
    row['payload'] = <String, Object?>{
      ...row['payload']! as Map<String, Object?>,
      'tampered': true
    };
  }

  @override
  Future<LedgerSegment> segmentAfter(int afterSeq, {int limit = 500}) async {
    reads++;
    final slice =
        rows.where((r) => (r['seq']! as int) > afterSeq).take(limit).toList();
    return LedgerSegment(
      installKeyFingerprint: installKeyFingerprint,
      rows: slice,
      firstSeq: slice.isEmpty ? 0 : slice.first['seq']! as int,
      lastSeq: slice.isEmpty ? afterSeq : slice.last['seq']! as int,
      lastHash: slice.isEmpty
          ? (rows.isEmpty
              ? genesisHash(installKeyFingerprint)
              : rows.last['hash']! as String)
          : slice.last['hash']! as String,
      headSeq: rows.length,
    );
  }

  @override
  Future<List<Map<String, Object?>>> dailySummaries(
          String childId, String fromDate, String toDate) async =>
      <Map<String, Object?>>[
        <String, Object?>{
          'childId': childId,
          'date': fromDate,
          'attentiveSeconds': 600
        },
        if (fromDate != toDate)
          <String, Object?>{
            'childId': childId,
            'date': toDate,
            'attentiveSeconds': 1200
          },
      ];
}

// Portal-side hashing (what the real portal implements from
// LEDGER_HASHING.md). Kept independent of the Core on purpose.

/// Genesis hash for an install.
String genesisHash(String fingerprint) => sha256
    .convert(utf8.encode('binocula-ledger-genesis:$fingerprint'))
    .toString();

/// Hash of one row by the rule.
String rowHash({
  required String prevHash,
  required int seq,
  required String? sessionId,
  required int tsMono,
  required String type,
  required String canonicalPayload,
}) =>
    sha256
        .convert(utf8.encode(
            '$prevHash\n$seq\n${sessionId ?? 'null'}\n$tsMono\n$type\n$canonicalPayload'))
        .toString();

/// Verifies [rows] (ascending `seq`) continue a chain whose last known
/// hash is [prevHash]. Returns the first bad `seq`, or null when valid.
int? verifyChain(List<Map<String, Object?>> rows, String prevHash) {
  var prev = prevHash;
  for (final r in rows) {
    final expected = rowHash(
      prevHash: prev,
      seq: r['seq']! as int,
      sessionId: r['sessionId'] as String?,
      tsMono: r['tsMono']! as int,
      type: r['type']! as String,
      canonicalPayload: canonicalJson(r['payload']),
    );
    if (r['prevHash'] != prev || r['hash'] != expected) {
      return r['seq']! as int;
    }
    prev = expected;
  }
  return null;
}

/// The portal, in memory. One clinician with one signing key; one pairing
/// code outstanding at a time.
final class FakePortal implements PortalTransport {
  FakePortal();

  /// The clinician's key pair, made by [init].
  late final SimpleKeyPair clinicianKey;
  late final String clinicianPublicKeyBase64;
  final String clinicianKeyId = 'clin_key_01';

  /// The code the clinic issued, or null.
  PairingCode? outstandingCode;

  /// Registered device keys by token.
  final Map<String, List<int>> deviceKeysByToken = <String, List<int>>{};
  final Map<String, String> deviceKeyIds = <String, String>{};

  /// Rows received, by seq.
  final Map<int, Map<String, Object?>> received = <int, Map<String, Object?>>{};
  String? installFingerprint;
  int pushes = 0;
  int pullCalls = 0;
  List<List<Map<String, Object?>>> summaries = <List<Map<String, Object?>>>[];

  /// Items the clinician queued, oldest first.
  final List<PortalItem> queue = <PortalItem>[];

  /// Set to make the next call fail with this classification.
  PortalFailure? failNextWith;
  bool unreachable = false;
  int unpaired = 0;

  /// Generates the clinician key.
  Future<void> init() async {
    clinicianKey = await Ed25519()
        .newKeyPairFromSeed(List<int>.generate(32, (i) => 100 + i));
    final pub = await clinicianKey.extractPublicKey();
    clinicianPublicKeyBase64 = base64Encode(pub.bytes);
  }

  /// The clinic issues a code to read to the parent.
  PairingCode issueCode([String body = 'ABCD123']) =>
      outstandingCode = PairingCode.fromBody(body);

  /// Signs [document] as the clinician.
  Future<Map<String, Object?>> sign(Map<String, Object?> document) async {
    final body = <String, Object?>{
      ...document,
      'source': 'clinician',
      'signedBy': clinicianKeyId
    }..remove('signature');
    final sig = await Ed25519()
        .sign(utf8.encode(canonicalJson(body)), keyPair: clinicianKey);
    return <String, Object?>{...body, 'signature': base64Encode(sig.bytes)};
  }

  /// Queues a signed prescription for the next pull.
  Future<void> prescribe(Map<String, Object?> document) async =>
      queue.add(PortalItem(kind: 'prescription', body: await sign(document)));

  void _gate(String token) {
    if (unreachable) {
      throw const PortalException(PortalFailure.unreachable, 'offline');
    }
    if (failNextWith != null) {
      final f = failNextWith!;
      failNextWith = null;
      throw PortalException(f, 'injected');
    }
    if (!deviceKeysByToken.containsKey(token)) {
      throw const PortalException(PortalFailure.unauthorized);
    }
  }

  @override
  Future<PairResponse> pair(String code, String devicePublicKey) async {
    if (unreachable) {
      throw const PortalException(PortalFailure.unreachable, 'offline');
    }
    if (outstandingCode == null || outstandingCode!.normalized != code) {
      throw const PortalException(PortalFailure.badPairingCode);
    }
    outstandingCode = null;
    final token = 'tok_${deviceKeysByToken.length + 1}';
    deviceKeysByToken[token] = base64Decode(devicePublicKey);
    deviceKeyIds[token] = 'dev_${deviceKeysByToken.length}';
    return PairResponse(
      pairingId: 'pair_1',
      clinicianKeyId: clinicianKeyId,
      clinicianPublicKey: clinicianPublicKeyBase64,
      clinicianDisplayName: 'Dr Rao, City Eye Clinic',
      deviceKeyId: deviceKeyIds[token]!,
      deviceToken: token,
    );
  }

  @override
  Future<PushAck> pushSegment(String deviceToken, SignedSegment segment) async {
    _gate(deviceToken);
    pushes++;
    final ok = await verifyEd25519(SignedSegment.signedBytesOf(segment.body),
        segment.signature, deviceKeysByToken[deviceToken]!);
    if (!ok || segment.deviceKeyId != deviceKeyIds[deviceToken]) {
      throw const PortalException(
          PortalFailure.unauthorized, 'bad device signature');
    }
    final fp = segment.body['installKeyFingerprint']! as String;
    installFingerprint ??= fp;
    if (fp != installFingerprint) {
      throw const PortalException(
          PortalFailure.chainRejected, 'different install');
    }
    final rows = (segment.body['rows']! as List).cast<Map<String, Object?>>();
    final firstSeq = segment.body['firstSeq']! as int;
    // The chain continues from what we hold; rows we already have are
    // checked against our copy and otherwise ignored.
    final prev = firstSeq <= 1
        ? genesisHash(fp)
        : received[firstSeq - 1]?['hash'] as String?;
    if (prev == null) {
      throw PortalException(
          PortalFailure.chainRejected, 'gap before $firstSeq');
    }
    final bad = verifyChain(rows, prev);
    if (bad != null) {
      throw PortalException(PortalFailure.chainRejected, 'row $bad');
    }
    for (final r in rows) {
      final seq = r['seq']! as int;
      if (received.containsKey(seq) && received[seq]!['hash'] != r['hash']) {
        throw PortalException(
            PortalFailure.chainRejected, 'row $seq differs from the copy held');
      }
      received[seq] = r;
    }
    return PushAck(acceptedThroughSeq: segment.body['lastSeq']! as int);
  }

  @override
  Future<void> pushSummaries(
      String deviceToken, List<Map<String, Object?>> rows) async {
    _gate(deviceToken);
    summaries.add(rows);
  }

  @override
  Future<PullResponse> pull(String deviceToken, String cursor) async {
    _gate(deviceToken);
    pullCalls++;
    final from = int.tryParse(cursor) ?? 0;
    return PullResponse(
        items: queue.sublist(from), cursor: queue.length.toString());
  }

  @override
  Future<void> unpair(String deviceToken) async {
    _gate(deviceToken);
    deviceKeysByToken.remove(deviceToken);
    unpaired++;
  }
}

/// Context with fakes for everything F5 touches.
final class FakeContext implements FeatureContext {
  FakeContext(this.store, this.clock, this.ledger);
  @override
  final MemoryStore store;
  @override
  final FixedClock clock;
  final FakeLedger ledger;
  @override
  final ListLogger logger = ListLogger();
  final List<KitEvent> published = <KitEvent>[];
  final FakeScheduler fakeScheduler = FakeScheduler();
  final MemorySecrets fakeSecrets = MemorySecrets();
  @override
  void publish(KitEvent event) => published.add(event);
  @override
  KitScheduler get scheduler => fakeScheduler;
  @override
  KitGeometry get geometry => throw UnsupportedError('no session');
  @override
  LedgerExport get ledgerExport => ledger;
  @override
  KitSecretStore get secrets => fakeSecrets;
  @override
  T? capability<T>(Capability capability) => null;
}

/// A ready-to-use feature with its fakes, paired or not.
final class Rig {
  Rig._(this.portal, this.context, this.registry, this.feature);
  final FakePortal portal;
  final FakeContext context;
  final FakeRegistry registry;
  final F5ClinicianFeature feature;

  /// Builds the rig on 12 January 2027 with a three-row ledger.
  static Future<Rig> build({bool paired = true, bool consent = true}) async {
    final portal = FakePortal();
    await portal.init();
    final ledger = FakeLedger(
        '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e');
    ledger.add('SessionStarted', <String, Object?>{'childId': childId},
        sessionId: '7a2d1d3e-0000-4000-8000-00000000abcd', tsMono: 1000);
    ledger.add('SessionTick', <String, Object?>{'attentive': true},
        sessionId: '7a2d1d3e-0000-4000-8000-00000000abcd', tsMono: 2000);
    ledger.add('SessionEnded', <String, Object?>{'endReason': 'completed'},
        sessionId: '7a2d1d3e-0000-4000-8000-00000000abcd', tsMono: 3000);
    final context = FakeContext(
        MemoryStore(), FixedClock(DateTime.utc(2027, 1, 12, 16)), ledger);
    final registry = FakeRegistry();
    final feature = F5ClinicianFeature(
        transport: portal, childId: childId, random: _SeededRandom());
    feature.register(registry, context);
    await feature.restore();
    if (paired) {
      portal.issueCode();
      final err = await feature.pair(
          'abcd-123${PairingCode.checkCharacter('ABCD123').toLowerCase()}');
      if (err != null) {
        throw StateError('pairing failed: $err');
      }
    }
    if (paired && consent) {
      await feature.grantConsent(shareDailySummaries: true);
    }
    return Rig._(portal, context, registry, feature);
  }
}

final class _SeededRandom implements Random {
  int _state = 7;
  @override
  int nextInt(int max) {
    _state = (_state * 1103515245 + 12345) & 0x7fffffff;
    return _state % max;
  }

  @override
  bool nextBool() => nextInt(2) == 1;
  @override
  double nextDouble() => nextInt(1 << 30) / (1 << 30);
}

/// Validates a document against `<file>` in `Specs/schemas`.
List<String> validateDocument(String file, Map<String, Object?> doc) {
  final dir = Directory('${repoRoot().path}/Specs/schemas');
  final raw = <String, Map<String, Object?>>{
    for (final f in dir.listSync().whereType<File>())
      if (f.path.endsWith('.schema.json'))
        f.uri.pathSegments.last:
            jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
  };
  final schema = JsonSchema.create(raw[file]!,
      refProvider:
          RefProvider.sync((ref) => raw[Uri.parse(ref).pathSegments.last]));
  return schema
      .validate(doc)
      .errors
      .map((e) => '${e.instancePath}: ${e.message}')
      .toList();
}

/// Validates an event payload against `events.schema.json#/$defs/<name>`.
List<String> validateEvent(String schemaName, Map<String, Object?> payload) {
  final dir = Directory('${repoRoot().path}/Specs/schemas');
  final raw = <String, Map<String, Object?>>{
    for (final f in dir.listSync().whereType<File>())
      if (f.path.endsWith('.schema.json'))
        f.uri.pathSegments.last:
            jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
  };
  final schema = JsonSchema.create(raw['events.schema.json']!,
      refProvider:
          RefProvider.sync((ref) => raw[Uri.parse(ref).pathSegments.last]));
  return schema
      .resolvePath(Uri.parse('#/\$defs/$schemaName'))
      .validate(payload)
      .errors
      .map((e) => '${e.instancePath}: ${e.message}')
      .toList();
}

/// The example clinician prescription, unsigned (the portal signs it).
Map<String, Object?> exampleRx(
    {String id = '7a2d1d3e-0000-4000-8000-00000000aaab',
    String validFrom = '2027-01-10',
    int dailyMinutes = 60}) {
  final f = File(
      '${repoRoot().path}/Specs/schemas/examples/valid/prescription/clinician_fixed.json');
  final doc = (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>();
  doc['id'] = id;
  doc['validFrom'] = validFrom;
  doc['dailyMinutes'] = dailyMinutes;
  doc.remove('signature');
  return doc;
}
