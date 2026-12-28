/// The feature: registration, settings, the gate and the encoder.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f8_stereo/f8_stereo.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late FakeContext context;
  late FakeRegistry registry;
  late F8StereoFeature f8;
  final phone = iphone12();
  final request = EncoderRequest(
      viewportWidthPx: phone.widthPx,
      viewportHeightPx: phone.heightPx,
      pxPerCm: phone.pxPerCm,
      amblyopicEye: 'left');

  setUp(() {
    context = FakeContext(MemoryStore(), FixedClock(DateTime.utc(2027, 1, 12)));
    registry = FakeRegistry();
    f8 = F8StereoFeature(childAgeYears: 6);
    f8.register(registry, context);
  });

  test('registers the display mode and the capability', () {
    expect(registry.modes, [f8]);
    expect(registry.provided[Capability.splitStereoEncoder], same(f8));
    expect(f8.mode, 'splitStereo');
    expect(f8.viewers.map((v) => v.id), contains('cardboard_v2'));
  });

  test('without a viewer the encoder refuses and the gate blocks', () {
    expect(() => f8.encoderParams(request), throwsStateError);
    final s = f8.setup(request, phoneWidthCm: phone.widthCm);
    expect(s.readiness.blocks, [StereoBlock.noViewer]);
    expect(s.encoder, isNull);
    expect(f8.describeLayout(request), 'no viewer');
  });

  test('settings persist and the gate reflects them', () async {
    expect(await f8.setViewer('nope'), isFalse);
    expect(await f8.setViewer('cardboard_v2'), isTrue);
    expect(await f8.setChildIpdMm(30), isFalse, reason: 'measurement error');
    expect(await f8.setChildIpdMm(60), isTrue);
    var s = f8.setup(request, phoneWidthCm: phone.widthCm);
    expect(s.readiness.ready, isTrue);
    expect(s.readiness.warnings, [StereoWarning.vendorAgeUnknown]);
    expect(s.encoder!['type'], 'splitStereo');
    expect(s.encoder!['ipdPx'], closeTo(6.4 * phone.pxPerCm, 1e-9));
    expect(s.encoder!['lensDistortion'], [0.34, 0.55]);
    expect(s.effectiveDistanceCm, 3.9);
    expect(s.alignment!.left.$1, lessThan(phone.widthPx / 4));
    expect(s.alignment!.right.$1, greaterThan(3 * phone.widthPx / 4));
    expect(f8.describeLayout(request), contains('"opticalCenterX"'));
    // A small IPD on a fixed-lens viewer: blocked by the viewer's range.
    await f8.setChildIpdMm(50);
    s = f8.setup(request, phoneWidthCm: phone.widthCm);
    expect(
        s.readiness.blocks,
        containsAll(
            [StereoBlock.ipdBelowViewer, StereoBlock.ipdBelowEvidence]));
    // On the adjustable viewer, only the evidence block remains until the
    // clinician opts in.
    await f8.setViewer('adjustable_generic');
    expect(f8.setup(request, phoneWidthCm: phone.widthCm).readiness.blocks,
        [StereoBlock.ipdBelowEvidence]);
    await f8.setClinicianAllowsSmallIpd(allowed: true);
    s = f8.setup(request, phoneWidthCm: phone.widthCm);
    expect(s.readiness.ready, isTrue);
    expect(
        s.readiness.warnings,
        containsAll([
          StereoWarning.ipdBelowEvidenceAllowed,
          StereoWarning.vendorAgeUnknown
        ]));
    // Restart.
    final again = F8StereoFeature(childAgeYears: 6);
    again.register(FakeRegistry(), context);
    expect(again.viewer, isNull);
    await again.restore();
    expect(again.viewer!.id, 'adjustable_generic');
    expect(again.childIpdMm, 50);
    expect((await again.status())['clinicianAllowsSmallIpd'], isTrue);
    expect((await again.status())['minStudiedIpdMm'], 52);
  });

  test('a phone that does not fit the viewer is blocked', () async {
    await f8.setViewer('cardboard_v1');
    await f8.setChildIpdMm(60);
    expect(f8.check(request, phoneWidthCm: 14.67).blocks,
        [StereoBlock.phoneDoesNotFit]);
    expect(f8.check(request, phoneWidthCm: 13.0).ready, isTrue);
  });
}
