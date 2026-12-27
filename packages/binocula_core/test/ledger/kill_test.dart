/// The ledger kill test (design section 5.6): SIGKILL a writer mid-flight
/// and prove that the on-disk ledger is a valid chain that lost at most one
/// second of appends and nothing that was reported committed.
///
/// Tagged `kill` so it can be excluded on machines where spawning `dart run`
/// is slow; CI runs it.
@Tags(['kill'])
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

import 'kill_writer_main.dart';

void main() {
  test('SIGKILL loses at most one second and never a committed row', () async {
    final tmp = Directory.systemTemp.createTempSync('binocula_kill');
    final dbPath = '${tmp.path}/ledger.db';
    final mirrorDir = '${tmp.path}/mirror';
    final dartExe = Platform.resolvedExecutable;
    final process = await Process.start(dartExe,
        ['run', 'test/ledger/kill_writer_main.dart', dbPath, mirrorDir]);
    final appended = <int>[];
    final committed = <int>[];
    final lines =
        process.stdout.transform(utf8.decoder).transform(const LineSplitter());
    final done = lines.listen((line) {
      final parts = line.split(' ');
      if (parts[0] == 'appended') appended.add(int.parse(parts[1]));
      if (parts[0] == 'committed') committed.add(int.parse(parts[1]));
    });
    process.stderr.transform(utf8.decoder).listen(stderr.write);
    // Wait until at least three commits have been reported, then kill
    // without warning somewhere between flushes.
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (committed.length < 3 && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(committed.length, greaterThanOrEqualTo(3),
        reason: 'writer did not start');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    process.kill(ProcessSignal.sigkill);
    await process.exitCode;
    await done.cancel();

    final db = CoreDatabase.open(dbPath, migrations: coreMigrations);
    final ledger = Ledger(db, FileKeyStore(Directory(mirrorDir)), SystemClock(),
        installKeyFingerprint: 'f' * 64);
    await ledger.open();
    final report = ledger.verify();
    expect(report.integrity, LedgerIntegrity.ok,
        reason: 'chain must be intact');
    final onDisk = ledger.head.seq;
    final lastCommitted = committed.last;
    final lastAppended = appended.last;
    expect(onDisk, greaterThanOrEqualTo(lastCommitted),
        reason: 'a reported commit was lost');
    // One second of ticks is 20 rows at 50 ms; allow timer jitter.
    expect(lastAppended - onDisk, lessThanOrEqualTo(25),
        reason: 'lost more than one second of appends');
    expect(ledger.integrityAtOpen, isNot(LedgerIntegrity.behindMirror));
    db.close();
    tmp.deleteSync(recursive: true);
  });
}
