/// The feature as a whole: registration, pairing, consent, event-driven
/// sync, follow-up reminders, unpairing and the audit trail.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f5_clinician/f5_clinician.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('registers both capabilities and both subscriptions', () async {
    final rig = await Rig.build(paired: false);
    expect(rig.registry.provided[Capability.prescription],
        isA<PrescriptionProvider>());
    expect(rig.registry.provided[Capability.prescription],
        isA<PrescriptionSource>());
    expect(rig.registry.provided[Capability.sync], same(rig.feature));
    expect(rig.registry.handlers.keys,
        containsAll([EventType.sessionEnded, EventType.adverseEventReported]));
    expect(rig.feature.canSync, isFalse);
    final status = await rig.feature.status();
    expect(status.paired, isFalse);
    expect(status.consentActive, isFalse);
  });

  test('pairing needs a valid code and the portal; token goes to secrets',
      () async {
    final rig = await Rig.build(paired: false);
    expect(await rig.feature.pair('ABCD-1234'), 'badCode');
    final code = rig.portal.issueCode('XYZ1234');
    expect(
        await rig.feature
            .pair('ABCD123${PairingCode.checkCharacter('ABCD123')}'),
        'badPairingCode');
    rig.portal.unreachable = true;
    expect(await rig.feature.pair(code.display), 'unreachable');
    rig.portal.unreachable = false;
    expect(await rig.feature.pair(code.display), isNull);
    expect(await rig.feature.pair(code.display), 'alreadyPaired');
    expect(
        rig.feature.pairing!.clinicianDisplayName, 'Dr Rao, City Eye Clinic');
    expect(rig.context.fakeSecrets.values.keys,
        containsAll([deviceTokenSecret, deviceSeedSecret]));
    expect(
        rig.context.store.values.values.any((v) => v.contains('tok_')), isFalse,
        reason: 'the token never reaches the database');
    expect(rig.feature.canSync, isFalse, reason: 'no consent yet');
    expect((await rig.feature.syncNow()).error, 'noConsent');
    expect(rig.portal.pushes, 0);
    await rig.feature.grantConsent(shareDailySummaries: false);
    expect(rig.feature.canSync, isTrue);
    final r = await rig.feature.syncNow();
    expect(r.ok, isTrue);
    expect(rig.portal.summaries, isEmpty, reason: 'summaries not consented');
    expect((await rig.feature.auditEntries()).map((e) => e.action).toList(),
        ['paired', 'consentGranted', 'segmentPushed']);
  });

  test('revoking consent stops sync at once; a session end no longer syncs',
      () async {
    final rig = await Rig.build();
    rig.registry.deliver(Delivered(EventType.sessionEnded, {},
        seq: 3, tsWall: '2027-01-12T16:00:00Z'));
    await rig.feature.settle();
    expect(rig.portal.received.length, 3);
    await rig.feature.revokeConsent();
    expect(rig.feature.canSync, isFalse);
    rig.context.ledger.add('SessionStarted', {'childId': childId}, tsMono: 9);
    rig.registry.deliver(Delivered(EventType.sessionEnded, {},
        seq: 4, tsWall: '2027-01-12T17:00:00Z'));
    await rig.feature.settle();
    expect(rig.portal.received.length, 3);
    expect((await rig.feature.syncNow()).error, 'noConsent');
    expect((await rig.feature.auditEntries()).last.action, 'consentRevoked');
  });

  test('an adverse-event report syncs straight away', () async {
    final rig = await Rig.build();
    rig.context.ledger.add(
        'AdverseEventReported',
        {
          'reportId': '7a2d1d3e-0000-4000-8000-00000000eeee',
          'kind': 'headache',
          'severity': 'mild',
          'reportedBy': 'parent'
        },
        tsMono: 5000);
    rig.registry.deliver(Delivered(
        EventType.adverseEventReported, {'kind': 'headache'},
        seq: 4, tsWall: '2027-01-12T16:30:00Z', source: 'f2_parent_home'));
    await rig.feature.settle();
    expect(rig.portal.received[4]!['type'], 'AdverseEventReported');
  });

  test('follow-up reminder appears in the week before and is cancelled after',
      () async {
    final rig = await Rig.build();
    await rig.portal.prescribe(exampleRx());
    await rig.feature.syncNow();
    expect(rig.context.fakeScheduler.reminders, isEmpty,
        reason: '26 days away');
    rig.context.clock.current = DateTime.utc(2027, 2, 1, 9);
    await rig.feature.refreshFollowUpReminder();
    expect(rig.context.fakeScheduler.reminders[followUpReminderId]!.body,
        'The follow-up visit is in 6 days.');
    rig.context.clock.current = DateTime.utc(2027, 2, 7, 9);
    await rig.feature.refreshFollowUpReminder();
    expect(rig.context.fakeScheduler.reminders[followUpReminderId]!.body,
        'The follow-up visit is today.');
    rig.context.clock.current = DateTime.utc(2027, 2, 8, 9);
    await rig.feature.refreshFollowUpReminder();
    expect(rig.context.fakeScheduler.reminders, isEmpty,
        reason: 'next one is 4 April, 55 days away');
    expect(rig.feature.nextFollowUp, '2027-04-04');
  });

  test('unpairing forgets token, pairing and device key; prescriptions stay',
      () async {
    final rig = await Rig.build();
    final firstKey = List<int>.of(rig.portal.deviceKeysByToken.values.single);
    await rig.portal.prescribe(exampleRx());
    await rig.feature.syncNow();
    await rig.feature.unpair();
    expect(rig.portal.unpaired, 1);
    expect(rig.context.fakeSecrets.values, isEmpty);
    expect(rig.feature.pairing, isNull);
    expect(rig.feature.canSync, isFalse);
    expect(rig.feature.prescriptions.current, isNotNull);
    expect((await rig.feature.syncNow()).error, 'notPaired');
    // Re-pairing makes a new device key.
    rig.portal.issueCode('NEWC0DE');
    expect(
        await rig.feature
            .pair('NEWC-0DE${PairingCode.checkCharacter('NEWC0DE')}'),
        isNull);
    expect(rig.portal.deviceKeysByToken.length, 1,
        reason: 'the portal forgot the old token');
    expect(rig.portal.deviceKeysByToken.values.single, isNot(firstKey));
  });

  test('a token the portal no longer accepts drops the pairing locally',
      () async {
    final rig = await Rig.build();
    rig.portal.deviceKeysByToken.clear();
    final r = await rig.feature.syncNow();
    expect(r.error, 'unauthorized');
    expect(rig.feature.pairing, isNull);
    expect((await rig.feature.status()).paired, isFalse);
    expect((await rig.feature.auditEntries()).last.detail['by'], 'portal');
  });

  test('state survives a restart', () async {
    final rig = await Rig.build();
    await rig.portal.prescribe(exampleRx());
    await rig.feature.syncNow();
    final again = F5ClinicianFeature(transport: rig.portal, childId: childId);
    again.register(FakeRegistry(), rig.context);
    await again.restore();
    expect(again.pairing!.pairingId, 'pair_1');
    expect(again.canSync, isTrue);
    expect(again.prescriptions.current!.id, exampleRx()['id']);
    final r = await again.syncNow();
    expect(r.ok, isTrue);
    expect(r.pushedRows, 0, reason: 'cursor was kept');
  });
}
