/// The append-only dose ledger (design section 5.6).
///
/// Every event the Core or a feature publishes (except `AttentionSample`,
/// which is folded into ticks) becomes one row here. Rows are hash-chained;
/// the chain head is mirrored into the [KeyStore] after every commit so that
/// deleting the database, or truncating it, is detected at the next launch.
///
/// Writing is batched: [append] assigns `seq` and `hash` immediately and
/// buffers the row; [flush] writes every buffered row in one transaction with
/// `synchronous=FULL`. The session engine flushes once per second, so a crash
/// or power loss loses at most one second of ticks (verified by the kill test
/// in `test/ledger/kill_test.dart`).
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

import '../common/clock.dart';
import '../security/key_store.dart';
import '../store/database.dart';
import 'canonical_json.dart';
import 'hash_chain.dart';
import 'json_util.dart';

/// One ledger row, exactly as stored (`ledger_event.schema.json`).
final class LedgerEvent {
  /// Creates a row. [canonicalPayload] is the text that was hashed.
  const LedgerEvent({
    required this.seq,
    required this.sessionId,
    required this.tsWall,
    required this.tsMono,
    required this.type,
    required this.canonicalPayload,
    required this.prevHash,
    required this.hash,
    required this.source,
  });

  /// An event that is not written to the ledger (`AttentionSample`), with
  /// `seq = -1` and empty hashes. Used by the Kernel so publishers get a
  /// uniform return type.
  LedgerEvent.unpersisted(
    this.type,
    Map<String, Object?> payload, {
    required this.sessionId,
    required this.source,
    required this.tsWall,
    required this.tsMono,
  })  : seq = -1,
        canonicalPayload = canonicalJson(payload),
        prevHash = '',
        hash = '';

  /// Ledger-wide row number starting at 1.
  final int seq;

  /// Owning session, or null for app-level events.
  final String? sessionId;

  /// Wall time as stored (`common.schema.json#/$defs/timestamp`).
  final String tsWall;

  /// Monotonic milliseconds.
  final int tsMono;

  /// Event type.
  final EventType type;

  /// Canonical JSON text of the payload.
  final String canonicalPayload;

  /// Hash of the previous row (or genesis).
  final String prevHash;

  /// This row's hash.
  final String hash;

  /// `core` or a feature id.
  final String source;

  /// The payload parsed back into a map.
  Map<String, Object?> get payload => (jsonDecodeMap(canonicalPayload));

  /// JSON form matching `ledger_event.schema.json`.
  Map<String, Object?> toJson() => <String, Object?>{
        'seq': seq,
        'sessionId': sessionId,
        'tsWall': tsWall,
        'tsMono': tsMono,
        'type': type.schemaName,
        'payload': payload,
        'prevHash': prevHash,
        'hash': hash,
        'source': source,
      };
}

/// Where the chain currently ends.
final class LedgerHead {
  /// Creates a head. `seq` 0 with the genesis hash means an empty ledger.
  const LedgerHead(this.seq, this.hash);

  /// Last written `seq`, or 0.
  final int seq;

  /// Last written hash, or the genesis hash.
  final String hash;

  @override
  String toString() => '$seq:$hash';

  /// Parses the `seq:hash` form stored in the key store.
  static LedgerHead parse(String text) {
    final i = text.indexOf(':');
    return LedgerHead(int.parse(text.substring(0, i)), text.substring(i + 1));
  }
}

/// What [Ledger.open] found when comparing the database with the mirrored
/// head, and what [Ledger.verify] found when walking the chain.
enum LedgerIntegrity {
  /// Database and mirror agree (or this is a first launch).
  ok,

  /// The database is behind the mirror: rows were lost or the file was
  /// replaced. Therapy continues; the clinician sees a flag.
  behindMirror,

  /// The database is ahead of the mirror. Happens only if the key store write
  /// failed after a commit; treated as a warning and the mirror is repaired.
  aheadOfMirror,

  /// A row's hash does not match its contents or its predecessor.
  chainBroken,
}

/// Result of a full chain walk.
final class VerifyReport {
  /// Creates a report.
  const VerifyReport(this.integrity, this.rowsChecked, {this.firstBadSeq});

  /// Outcome.
  final LedgerIntegrity integrity;

  /// How many rows were examined.
  final int rowsChecked;

  /// The first row that failed, if any.
  final int? firstBadSeq;
}

/// Where modules send events. The [Ledger] implements it directly; the
/// kernel wraps it so subscribers are notified after the row is appended.
abstract interface class EventSink {
  /// Records an event and returns the ledger row.
  LedgerEvent record(
    EventType type,
    Map<String, Object?> payload, {
    String? sessionId,
    String source = 'core',
  });
}

/// The ledger service.
final class Ledger implements EventSink {
  /// Creates a ledger over [database] whose chain is bound to
  /// [installKeyFingerprint] and whose head is mirrored in [keyStore].
  Ledger(
    this.database,
    this.keyStore,
    this.clock, {
    required this.installKeyFingerprint,
  });

  /// Backing database (table `core_ledger_events`).
  final CoreDatabase database;

  /// Mirror of the chain head.
  final KeyStore keyStore;

  /// Source of `tsWall` and `tsMono`.
  final KitClock clock;

  /// Binds the genesis hash to this install.
  final String installKeyFingerprint;

  final List<LedgerEvent> _buffer = <LedgerEvent>[];
  LedgerHead? _head;
  LedgerIntegrity _integrity = LedgerIntegrity.ok;
  Timer? _autoFlush;

  /// The chain head including buffered (not yet committed) rows.
  LedgerHead get head => _head ?? _emptyHead;

  LedgerHead get _emptyHead =>
      LedgerHead(0, genesisHash(installKeyFingerprint));

  /// What [open] concluded.
  LedgerIntegrity get integrityAtOpen => _integrity;

  /// Number of appended rows not yet committed.
  int get pending => _buffer.length;

  /// Loads the head from the database and compares it with the mirror.
  ///
  /// Must be called once before [append]. Sets [integrityAtOpen]; on
  /// [LedgerIntegrity.aheadOfMirror] the mirror is rewritten to match the
  /// database, since the database is the record and the mirror only guards
  /// against loss.
  Future<void> open() async {
    final rows = database.db.select(
        'SELECT seq, hash FROM core_ledger_events ORDER BY seq DESC LIMIT 1');
    final dbHead = rows.isEmpty
        ? _emptyHead
        : LedgerHead(rows.first['seq'] as int, rows.first['hash'] as String);
    final mirrorText = await keyStore.read(KeyStoreKeys.ledgerHead);
    final mirror = mirrorText == null ? null : LedgerHead.parse(mirrorText);
    if (mirror == null) {
      _integrity =
          dbHead.seq == 0 ? LedgerIntegrity.ok : LedgerIntegrity.aheadOfMirror;
    } else if (mirror.seq == dbHead.seq && mirror.hash == dbHead.hash) {
      _integrity = LedgerIntegrity.ok;
    } else if (dbHead.seq < mirror.seq) {
      _integrity = LedgerIntegrity.behindMirror;
    } else if (dbHead.seq > mirror.seq) {
      _integrity = LedgerIntegrity.aheadOfMirror;
    } else {
      _integrity = LedgerIntegrity.chainBroken;
    }
    _head = dbHead;
    if (_integrity == LedgerIntegrity.aheadOfMirror) {
      await keyStore.write(KeyStoreKeys.ledgerHead, dbHead.toString());
    }
  }

  @override
  LedgerEvent record(
    EventType type,
    Map<String, Object?> payload, {
    String? sessionId,
    String source = 'core',
  }) =>
      append(type, payload, sessionId: sessionId, source: source);

  /// Appends an event. Assigns `seq`, computes the hash and buffers the row.
  /// Returns the row so callers can log or publish it. Throws [StateError]
  /// if [open] has not been called.
  LedgerEvent append(
    EventType type,
    Map<String, Object?> payload, {
    String? sessionId,
    String source = 'core',
  }) {
    final head = _head;
    if (head == null) throw StateError('Ledger.open() must be called first');
    final seq = head.seq + 1;
    final mono = clock.monotonicMs();
    final canonical = canonicalJson(payload);
    final hash = rowHash(
      prevHash: head.hash,
      seq: seq,
      sessionId: sessionId,
      tsMono: mono,
      type: type.schemaName,
      canonicalPayload: canonical,
    );
    final row = LedgerEvent(
      seq: seq,
      sessionId: sessionId,
      tsWall: formatTimestamp(clock.now()),
      tsMono: mono,
      type: type,
      canonicalPayload: canonical,
      prevHash: head.hash,
      hash: hash,
      source: source,
    );
    _buffer.add(row);
    _head = LedgerHead(seq, hash);
    return row;
  }

  /// Commits every buffered row in one transaction, then mirrors the head.
  /// Safe to call with nothing pending. Returns the number of rows written.
  Future<int> flush() async {
    if (_buffer.isEmpty) return 0;
    final batch = List<LedgerEvent>.of(_buffer);
    database.transaction(() {
      final stmt = database.db.prepare(
          'INSERT INTO core_ledger_events (seq, session_id, ts_wall, ts_mono, type, payload, prev_hash, hash, source) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)');
      try {
        for (final r in batch) {
          stmt.execute([
            r.seq,
            r.sessionId,
            r.tsWall,
            r.tsMono,
            r.type.schemaName,
            r.canonicalPayload,
            r.prevHash,
            r.hash,
            r.source,
          ]);
        }
      } finally {
        stmt.close();
      }
    });
    _buffer.removeRange(0, batch.length);
    await keyStore.write(KeyStoreKeys.ledgerHead,
        LedgerHead(batch.last.seq, batch.last.hash).toString());
    return batch.length;
  }

  /// Starts a periodic [flush] every [interval] (default one second).
  void startAutoFlush([Duration interval = const Duration(seconds: 1)]) {
    _autoFlush?.cancel();
    _autoFlush = Timer.periodic(interval, (_) => unawaited(flush()));
  }

  /// Stops the periodic flush and flushes once more.
  Future<void> stopAutoFlush() async {
    _autoFlush?.cancel();
    _autoFlush = null;
    await flush();
  }

  /// Rows of one session in order.
  List<LedgerEvent> eventsForSession(String sessionId) => _query(
      'SELECT * FROM core_ledger_events WHERE session_id = ? ORDER BY seq',
      [sessionId]);

  /// Rows with `seq` greater than [afterSeq], at most [limit].
  List<LedgerEvent> eventsAfter(int afterSeq, {int limit = 10000}) => _query(
      'SELECT * FROM core_ledger_events WHERE seq > ? ORDER BY seq LIMIT ?',
      [afterSeq, limit]);

  /// All committed rows in order. For tests and small ledgers; prefer
  /// [eventsAfter] in production paths.
  List<LedgerEvent> allEvents() =>
      _query('SELECT * FROM core_ledger_events ORDER BY seq', const []);

  /// The id of a session that has a `SessionStarted` row but no
  /// `SessionEnded` row, if any: what crash recovery must close.
  String? openSessionId() {
    final rows = database.db.select('''
      SELECT s.session_id FROM core_ledger_events s
      WHERE s.type = 'SessionStarted'
        AND NOT EXISTS (SELECT 1 FROM core_ledger_events e
                        WHERE e.session_id = s.session_id AND e.type = 'SessionEnded')
      ORDER BY s.seq DESC LIMIT 1''');
    return rows.isEmpty ? null : rows.first['session_id'] as String;
  }

  /// Walks the whole chain and recomputes every hash.
  VerifyReport verify() {
    var prev = genesisHash(installKeyFingerprint);
    var expectedSeq = 1;
    var checked = 0;
    for (final r in allEvents()) {
      final computed = rowHash(
        prevHash: prev,
        seq: r.seq,
        sessionId: r.sessionId,
        tsMono: r.tsMono,
        type: r.type.schemaName,
        canonicalPayload: r.canonicalPayload,
      );
      if (r.seq != expectedSeq || r.prevHash != prev || r.hash != computed) {
        return VerifyReport(LedgerIntegrity.chainBroken, checked,
            firstBadSeq: r.seq);
      }
      prev = r.hash;
      expectedSeq += 1;
      checked += 1;
    }
    return VerifyReport(LedgerIntegrity.ok, checked);
  }

  List<LedgerEvent> _query(String sql, List<Object?> params) => database.db
      .select(sql, params)
      .map((row) => LedgerEvent(
            seq: row['seq'] as int,
            sessionId: row['session_id'] as String?,
            tsWall: row['ts_wall'] as String,
            tsMono: row['ts_mono'] as int,
            type: EventTypeName.parse(row['type'] as String),
            canonicalPayload: row['payload'] as String,
            prevHash: row['prev_hash'] as String,
            hash: row['hash'] as String,
            source: row['source'] as String,
          ))
      .toList();
}
