/// Tests for the shell's screen models: the rules each Flutter screen
/// renders without holding any of its own.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  final now = DateTime.utc(2027, 1, 12, 9);

  group('ChildDraft', () {
    test('empty draft lists every problem', () {
      expect(
          const ChildDraft().validate(now),
          containsAll(<ChildDraftError>[
            ChildDraftError.nicknameEmpty,
            ChildDraftError.avatarUnknown,
            ChildDraftError.birthMonthInvalid,
            ChildDraftError.birthYearInvalid,
            ChildDraftError.eyeMissing,
          ]));
    });

    test('a complete draft saves as a profile with month and year only', () {
      const d = ChildDraft(
          nickname: '  Mia ',
          avatar: 'fox',
          birthMonth: 6,
          birthYear: 2021,
          amblyopicEye: 'left');
      expect(d.validate(now), isEmpty);
      final p = d.toProfile(id: 'c1', now: now);
      expect(p.nickname, 'Mia');
      expect(p.avatar, 'fox');
      expect(p.birthYear, 2021);
      expect(p.createdAt, '2027-01-12T09:00:00.000Z');
    });

    test('too young is advisory, future birth and too old are errors', () {
      const young = ChildDraft(
          nickname: 'Bo',
          avatar: 'owl',
          birthMonth: 1,
          birthYear: 2026,
          amblyopicEye: 'right');
      expect(young.validate(now), [ChildDraftError.youngerThanDesignedFor]);
      expect(young.canSave(now), isTrue);
      expect(young.copyWith(birthYear: 2028).canSave(now), isFalse);
      expect(young.copyWith(birthYear: 2005).canSave(now), isFalse);
      expect(() => young.copyWith(birthYear: 2028).toProfile(id: 'x', now: now),
          throwsStateError);
    });

    test('nickname length and unknown avatar', () {
      const d = ChildDraft(
          nickname: 'abcdefghijklmnopqrstu',
          avatar: 'dragon',
          birthMonth: 6,
          birthYear: 2020,
          amblyopicEye: 'left');
      expect(d.validate(now),
          [ChildDraftError.nicknameTooLong, ChildDraftError.avatarUnknown]);
    });
  });

  group('PinFlow', () {
    late ParentGate gate;
    setUp(() {
      gate = ParentGate(InMemoryKeyStore(), FakeClock(wall: now));
    });

    test('setup asks for confirmation, mismatch restarts, match stores',
        () async {
      final flow = await PinFlow.forGate(gate);
      expect(flow.mode, PinMode.setup);
      for (final d in '1234'.split('')) {
        flow.press(d);
      }
      expect(flow.canSubmit, isTrue);
      expect(await flow.submit(), PinOutcome.confirmNext);
      expect(flow.mode, PinMode.confirm);
      for (final d in '1235'.split('')) {
        flow.press(d);
      }
      expect(await flow.submit(), PinOutcome.mismatch);
      expect(flow.mode, PinMode.setup);
      for (final d in '1234'.split('')) {
        flow.press(d);
      }
      await flow.submit();
      for (final d in '1234'.split('')) {
        flow.press(d);
      }
      expect(await flow.submit(), PinOutcome.pinSet);
      expect(flow.mode, PinMode.unlock);
      expect(await gate.isConfigured, isTrue);
    });

    test('unlock: wrong pins count down to lockout, right pin opens', () async {
      await gate.setPin('2468');
      final flow = await PinFlow.forGate(gate);
      expect(flow.mode, PinMode.unlock);
      for (var i = 0; i < ParentGate.maxFailures - 1; i++) {
        for (final d in '0000'.split('')) {
          flow.press(d);
        }
        expect(await flow.submit(), PinOutcome.wrongPin);
        expect(flow.failuresLeft, ParentGate.maxFailures - 1 - i);
      }
      for (final d in '0000'.split('')) {
        flow.press(d);
      }
      expect(await flow.submit(), PinOutcome.lockedOut);
      expect(flow.lockedUntil, isNotNull);
      for (final d in '2468'.split('')) {
        flow.press(d);
      }
      expect(await flow.submit(), PinOutcome.lockedOut,
          reason: 'the right pin does not open a locked gate');
    });

    test('keypad: too short, max length, backspace, digits only', () async {
      await gate.setPin('123456');
      final flow = await PinFlow.forGate(gate);
      flow.press('1');
      expect(await flow.submit(), PinOutcome.tooShort);
      for (final d in '1234567'.split('')) {
        flow.press(d);
      }
      expect(flow.length, maxPinLength);
      flow.backspace();
      expect(flow.length, 5);
      flow.press('6');
      expect(() => flow.press('a'), throwsArgumentError);
      expect(await flow.submit(), PinOutcome.opened);
    });
  });

  group('Preflight', () {
    test('phone: four steps with the profile distance and brightness',
        () async {
      final rt = await Bootstrap.start(testConfig(clock: FakeClock(wall: now)));
      addTearDown(rt.shutdown);
      final geometry = rt.deviceGeometry;
      final p = Preflight.forDevice(geometry);
      expect(p.steps, PreflightStep.values);
      expect(p.distanceCm, geometry.defaultDistanceCm);
      expect(p.brightnessFraction, geometry.brightnessTargetFraction);
      expect(p.inViewer, isFalse);
      expect(p.complete, isFalse);
      expect(p.next, PreflightStep.glassesOn);
      for (final s in PreflightStep.values) {
        p.check(s);
      }
      expect(p.complete, isTrue);
      expect(p.next, isNull);
      p.toggle(PreflightStep.brightness);
      expect(p.isDone(PreflightStep.brightness), isFalse);
    });

    test('viewer: fixed distance', () async {
      final rt = await Bootstrap.start(testConfig(clock: FakeClock(wall: now)));
      addTearDown(rt.shutdown);
      final p = Preflight.forDevice(rt.deviceGeometry, inViewerDistanceCm: 6.5);
      expect(p.distanceCm, 6.5);
      expect(p.inViewer, isTrue);
    });
  });

  group('StartState', () {
    test('no prescription: parent needed, empty ring', () {
      const plan = DayPlan(
          date: '2027-01-12',
          gate:
              TherapyGateResult([TherapyBlock.noPrescription], <SafetyPause>[]),
          prescription: null,
          summary: null,
          nextBlockMinutes: null,
          contrast: null);
      final s = StartState.fromPlan(plan);
      expect(s.canPlay, isFalse);
      expect(s.needsParent, isTrue);
      expect(s.blockers, [StartBlocker.noPrescription]);
      expect(s.ringFraction, 0);
      expect(s.minutesPrescribed, 0);
    });

    test('mid-day: ring fraction and block minutes', () {
      final rx = exampleRamp();
      final plan = DayPlan(
          date: '2027-01-12',
          gate: const TherapyGateResult(<TherapyBlock>[], <SafetyPause>[]),
          prescription: rx,
          summary: DailySummary(
              childId: rx.childId,
              date: '2027-01-12',
              prescribedSeconds: 3600,
              attentiveSeconds: 1800,
              elapsedSeconds: 1900,
              pausedSeconds: 100,
              blocks: 1,
              pauseCount: 1,
              contrastMinPercent: 20,
              contrastMaxPercent: 20,
              distanceInRangeFraction: null,
              adverseEvents: 0,
              computedAt: '2027-01-12T09:00:00.000Z',
              lastLedgerSeq: 10),
          nextBlockMinutes: 30,
          contrast: const ContrastState(
              date: '2027-01-12',
              fellowContrastPercent: 20,
              previousPercent: null,
              policyType: 'ramp',
              reason: ContrastReason.initial,
              qualifyingMinutesObserved: 0));
      final s = StartState.fromPlan(plan);
      expect(s.canPlay, isTrue);
      expect(s.ringFraction, 0.5);
      expect(s.minutesDone, 30);
      expect(s.minutesPrescribed, 60);
      expect(s.blockMinutes, 30);
      expect(s.needsParent, isFalse);
    });

    test('done for today is a happy state, not a parent problem', () {
      final rx = exampleRamp();
      final plan = DayPlan(
          date: '2027-01-12',
          gate: const TherapyGateResult(<TherapyBlock>[], <SafetyPause>[]),
          prescription: rx,
          summary: null,
          nextBlockMinutes: null,
          contrast: const ContrastState(
              date: '2027-01-12',
              fellowContrastPercent: 20,
              previousPercent: null,
              policyType: 'ramp',
              reason: ContrastReason.initial,
              qualifyingMinutesObserved: 0));
      final s = StartState.fromPlan(plan);
      expect(s.doneForToday, isTrue);
      expect(s.needsParent, isFalse);
      expect(s.canPlay, isFalse);
    });
  });

  group('content choices', () {
    ContentItem item(String id, String title, int minutes, AgeBand band,
            {ContentLocatorKind kind = ContentLocatorKind.localFile}) =>
        ContentItem(
            id: id,
            title: title,
            durationMs: minutes * 60000,
            ageBand: band,
            locator: ContentLocator(
                kind: kind,
                uri: kind == ContentLocatorKind.localFile
                    ? '/videos/$id.mp4'
                    : 'https://cdn.example/$id.m3u8',
                drm: DrmScheme.none),
            sourceId: 'core');

    test('filters by age, fitting items first, then by title', () {
      final choices = choicesFor([
        item('a', 'Zebra tales', 20, AgeBand.years3to5),
        item('b', 'Apple song', 40, AgeBand.years3to5),
        item('c', 'Big kids only', 10, AgeBand.years7to12),
        item('d', 'Moon walk', 25, AgeBand.years5to7),
      ], blockMinutes: 25, ageYears: 6);
      expect(choices.map((c) => c.item.id), ['d', 'a', 'b']);
      expect(choices[0].fitsBlock, isTrue);
      expect(choices[2].fitsBlock, isFalse);
      expect(choices[2].minutes, 40);
    });

    test('no block length: nothing filtered on length', () {
      final choices = choicesFor(
          [item('b', 'Apple song', 40, AgeBand.years3to5)],
          blockMinutes: null, ageYears: 4);
      expect(choices.single.fitsBlock, isTrue);
    });

    test('refs: file for local, url for streams', () {
      expect(contentRefFor(item('a', 'A', 1, AgeBand.years3to5)),
          isA<FileContentRef>().having((r) => r.path, 'path', '/videos/a.mp4'));
      expect(
          contentRefFor(item('s', 'S', 1, AgeBand.years3to5,
              kind: ContentLocatorKind.hls)),
          isA<StreamContentRef>());
    });
  });

  group('LocalPrescriptionDraft', () {
    final geometry = TherapyGeometry.fromJson(loadSpecs().therapyGeometry);

    test('defaults are valid and build a schema-shaped prescription', () {
      const d = LocalPrescriptionDraft();
      expect(d.isValid, isTrue);
      final rx = d.toPrescription(
          id: 'rx1',
          childId: 'c1',
          validFrom: '2027-01-12',
          geometry: geometry);
      expect(rx.source, 'local');
      expect(rx.dailyMinutes, 60);
      expect(rx.contrastPolicy, isA<RampPolicy>());
      expect((rx.contrastPolicy as RampPolicy).startPercent, 20);
      expect(rx.maskPolicy.styles, ['blobs', 'bars', 'patches']);
      expect(rx.fixationBlur, isNotNull);
      expect(rx.clinicianLocked, isFalse);
      // Round-trips through the Core's own parser, which validates shape.
      final again = Prescription.fromJson(rx.toJson());
      expect(again.id, 'rx1');
    });

    test('age defaults: shorter blocks for the youngest', () {
      final young = LocalPrescriptionDraft.forAge(5);
      expect(young.maxBlockMinutes, 25);
      expect(young.dailyMinutes, 45);
      expect(LocalPrescriptionDraft.forAge(9).maxBlockMinutes, 30);
    });

    test('validation: ranges and block bounds', () {
      expect(const LocalPrescriptionDraft(dailyMinutes: 10).validate(), [
        PrescriptionDraftError.dailyMinutesOutOfRange,
        PrescriptionDraftError.blocksExceedDay
      ]);
      expect(const LocalPrescriptionDraft(dailyMinutes: 150).validate(),
          [PrescriptionDraftError.dailyMinutesOutOfRange]);
      expect(
          const LocalPrescriptionDraft(minBlockMinutes: 30, maxBlockMinutes: 20)
              .validate(),
          [PrescriptionDraftError.blockBoundsInvalid]);
      expect(
          const LocalPrescriptionDraft(
                  dailyMinutes: 20, minBlockMinutes: 25, maxBlockMinutes: 30)
              .validate(),
          [PrescriptionDraftError.blocksExceedDay]);
      expect(const LocalPrescriptionDraft(startPercent: 5).validate(),
          [PrescriptionDraftError.startPercentOutOfRange]);
      expect(
          const LocalPrescriptionDraft(fixationBlur: false)
              .toPrescription(
                  id: 'x',
                  childId: 'c',
                  validFrom: '2027-01-12',
                  geometry: geometry)
              .fixationBlur,
          isNull);
      expect(
          () => const LocalPrescriptionDraft(daysPerWeek: 0).toPrescription(
              id: 'x',
              childId: 'c',
              validFrom: '2027-01-12',
              geometry: geometry),
          throwsStateError);
    });
  });
}
