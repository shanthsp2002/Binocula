/// The writer process of the ledger kill test (not a test file itself).
///
/// Usage: `dart run test/ledger/kill_writer_main.dart <dbPath> <headMirrorPath>`
///
/// Opens a file-backed ledger, appends one tick every 50 ms and flushes once
/// per second, printing `appended <seq>` and `committed <seq>` lines as it
/// goes. The test kills this process with SIGKILL mid-flight and then checks
/// that the database on disk is a consistent chain that ends no more than
/// one second of ticks behind the last `appended` line.
library;

import 'dart:async';
import 'dart:io';

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';

/// A key store that writes the mirror to a file, so the killed process's
/// last mirror is visible to the test.
final class FileKeyStore implements KeyStore {
  FileKeyStore(this.dir);
  final Directory dir;
  File _file(String key) => File('${dir.path}/$key');

  @override
  Future<String?> read(String key) async =>
      _file(key).existsSync() ? _file(key).readAsStringSync() : null;

  @override
  Future<void> write(String key, String value) async {
    final tmp = File('${_file(key).path}.tmp');
    tmp.writeAsStringSync(value, flush: true);
    tmp.renameSync(_file(key).path);
  }

  @override
  Future<void> delete(String key) async {
    if (_file(key).existsSync()) _file(key).deleteSync();
  }
}

Future<void> main(List<String> args) async {
  final dbPath = args[0];
  final mirrorDir = Directory(args[1])..createSync(recursive: true);
  final db = CoreDatabase.open(dbPath, migrations: coreMigrations);
  final ledger = Ledger(db, FileKeyStore(mirrorDir), SystemClock(),
      installKeyFingerprint: 'f' * 64);
  await ledger.open();
  ledger.append(EventType.appForegrounded, {});
  await ledger.flush();
  stdout.writeln('committed ${ledger.head.seq}');
  var tickSeq = 0;
  Timer.periodic(const Duration(milliseconds: 50), (_) {
    final row = ledger.append(
        EventType.sessionTick,
        {
          'seq': tickSeq++,
          'playbackPositionMs': tickSeq * 50,
          'contrastPercent': 20,
          'maskSeed': 1
        },
        sessionId: '7a2d1d3e-0000-4000-8000-00000000abcd');
    stdout.writeln('appended ${row.seq}');
  });
  Timer.periodic(const Duration(seconds: 1), (_) async {
    final before = ledger.head.seq;
    await ledger.flush();
    stdout.writeln('committed $before');
  });
  // Run until killed.
  await Completer<void>().future;
}
