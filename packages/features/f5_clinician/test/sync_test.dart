/// The sync engine against the in-memory portal.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('pushes the whole chain in signed segments and the portal verifies it',
      () async {
    final rig = await Rig.build();
    for (var i = 0; i < 1200; i++) {
      rig.context.ledger
          .add('SessionTick', <String, Object?>{'i': i}, tsMono: 4000 + i);
    }
    final r = await rig.feature.syncNow();
    expect(r.ok, isTrue, reason: r.error);
    expect(r.pushedRows, 1203);
    expect(rig.portal.received.length, 1203);
    expect(rig.portal.pushes, 3);
    expect(rig.context.store.values['pushCursor'], '1203');
    expect(rig.portal.summaries.single.length, 2);
    final audit = await rig.feature.auditEntries();
    expect(audit.map((e) => e.action).where((a) => a == 'segmentPushed').length,
        3);
    expect(audit.any((e) => e.action == 'summariesPushed'), isTrue);
    // Nothing new: one empty read, no push.
    final again = await rig.feature.syncNow();
    expect(again.pushedRows, 0);
    expect(rig.portal.pushes, 3);
  });

  test('a tampered ledger is rejected by the portal and sync stops', () async {
    final rig = await Rig.build();
    rig.context.ledger.tamper(2);
    final r = await rig.feature.syncNow();
    expect(r.ok, isFalse);
    expect(r.error, 'chainRejected');
    expect(rig.portal.received, isEmpty);
    final status = await rig.feature.status();
    expect(status.chainRejected, isTrue);
    expect((await rig.feature.syncNow()).error, 'chainRejected');
    expect(rig.portal.pushes, 1, reason: 'no retry of a broken chain');
    expect((await rig.feature.auditEntries()).last.action, 'chainRejected');
  });

  test('failures back off exponentially and a parent sync clears it', () async {
    final rig = await Rig.build();
    rig.portal.unreachable = true;
    expect((await rig.feature.syncNow()).error, 'unreachable');
    expect(rig.feature.syncFailures, 1);
    expect((await rig.feature.syncNow()).error, 'backoff');
    rig.context.clock.advance(const Duration(seconds: 31));
    expect((await rig.feature.syncNow()).error, 'unreachable');
    expect(rig.feature.syncFailures, 2);
    rig.context.clock.advance(const Duration(seconds: 31));
    expect((await rig.feature.syncNow()).error, 'backoff',
        reason: 'second wait is 60 s');
    rig.portal.unreachable = false;
    final r = await rig.feature.syncNowFromParent();
    expect(r.ok, isTrue);
    expect(rig.feature.syncFailures, 0);
    expect((await rig.feature.status()).lastError, isNull);
    expect((await rig.feature.status()).lastSyncAt, isNotNull);
  });

  test('pull stores signed prescriptions, refuses tampered ones, keeps notes',
      () async {
    final rig = await Rig.build();
    await rig.portal.prescribe(exampleRx());
    final bad = await rig.portal.sign(exampleRx(
        id: '7a2d1d3e-0000-4000-8000-00000000aaac', dailyMinutes: 30));
    bad['dailyMinutes'] = 240;
    rig.portal.queue.add(PortalItem(kind: 'prescription', body: bad));
    rig.portal.queue.add(const PortalItem(kind: 'note', body: {
      'id': 'n1',
      'at': '2027-01-12T10:00:00Z',
      'text': 'Great week. Keep the 35 cm distance.'
    }));
    final r = await rig.feature.syncNow();
    expect(r.ok, isTrue);
    expect(r.receivedItems, 3);
    expect(rig.feature.prescriptions.documents.length, 1);
    expect(rig.feature.prescriptions.current!.dailyMinutes, 60);
    final published =
        rig.context.published.whereType<PrescriptionUpdatedEvent>();
    expect(published.single.source, 'clinician');
    expect(published.single.prescriptionId, exampleRx()['id']);
    expect(published.single.previousPrescriptionId, isNull);
    expect(validateEvent('PrescriptionUpdated', published.single.toJson()),
        isEmpty);
    final status = await rig.feature.status();
    expect(status.notes.single.text, contains('35 cm'));
    expect(status.prescriptionsReceived, 1);
    expect(status.nextFollowUp, '2027-02-07');
    final actions = (await rig.feature.auditEntries()).map((e) => e.action);
    expect(actions, contains('prescriptionReceived'));
    expect(actions, contains('prescriptionRefused'));
    // A second pull returns nothing new and publishes nothing more.
    await rig.feature.syncNow();
    expect(rig.context.published.length, 1);
    expect(rig.portal.pullCalls, 2);
  });

  test('a replacement prescription names the one it replaces', () async {
    final rig = await Rig.build();
    await rig.portal.prescribe(exampleRx());
    await rig.feature.syncNow();
    await rig.portal.prescribe(exampleRx(
        id: '7a2d1d3e-0000-4000-8000-00000000aaac',
        validFrom: '2027-01-12',
        dailyMinutes: 45));
    await rig.feature.syncNow();
    final events =
        rig.context.published.whereType<PrescriptionUpdatedEvent>().toList();
    expect(events.length, 2);
    expect(events.last.previousPrescriptionId, exampleRx()['id']);
    expect(rig.feature.prescriptions.current!.dailyMinutes, 45);
  });
}
