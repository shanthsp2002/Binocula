/// The headset safety gate.
library;

import 'package:f8_stereo/f8_stereo.dart';
import 'package:test/test.dart';

void main() {
  const viewer = ViewerProfile(
    id: 'test',
    name: 'Test viewer',
    lensSeparationMm: 62,
    screenToLensMm: 40,
    lensDistortion: [0.2, 0.1],
    ipdRangeMm: [55, 70],
    phoneWidthRangeCm: [12, 16],
    adjustableLenses: false,
    vendorMinAgeYears: 7,
  );

  StereoReadiness gate(
          {ViewerProfile? v = viewer,
          double? ipd = 60,
          int age = 8,
          bool allow = false,
          double phone = 14.6,
          double half = 7.3}) =>
      checkStereoGate(
          viewer: v,
          childIpdMm: ipd,
          childAgeYears: age,
          clinicianAllowsSmallIpd: allow,
          phoneWidthCm: phone,
          halfScreenWidthCm: half);

  test('ready when everything fits', () {
    final r = gate();
    expect(r.ready, isTrue);
    expect(r.warnings, isEmpty);
    expect(r.rules.maxContinuousMinutes, 15);
    expect(r.rules.breakMinutes, 5);
    expect(viewer.effectiveDistanceCm, 4.0);
  });

  test('each block', () {
    expect(gate(v: null).blocks, [StereoBlock.noViewer]);
    expect(gate(ipd: null).blocks, [StereoBlock.noIpd]);
    expect(gate(ipd: 54).blocks, [StereoBlock.ipdBelowViewer]);
    expect(gate(ipd: 71).blocks, [StereoBlock.ipdAboveViewer]);
    expect(gate(phone: 11.9).blocks, [StereoBlock.phoneDoesNotFit]);
    expect(gate(phone: 16.1).blocks, [StereoBlock.phoneDoesNotFit]);
    expect(gate(half: 3.0).blocks, [StereoBlock.screenTooNarrow]);
    expect(gate(age: 6).blocks, [StereoBlock.belowVendorAge]);
  });

  test('IPD below the studied range needs the clinician', () {
    const wide = ViewerProfile(
      id: 'w',
      name: 'w',
      lensSeparationMm: 60,
      screenToLensMm: 40,
      lensDistortion: [0, 0],
      ipdRangeMm: [48, 70],
      phoneWidthRangeCm: [12, 16],
      adjustableLenses: true,
      vendorMinAgeYears: 4,
    );
    expect(gate(v: wide, ipd: 50).blocks, [StereoBlock.ipdBelowEvidence]);
    final allowed = gate(v: wide, ipd: 50, allow: true);
    expect(allowed.ready, isTrue);
    expect(allowed.warnings, [StereoWarning.ipdBelowEvidenceAllowed]);
    expect(gate(v: wide, ipd: 52).blocks, isEmpty, reason: '52 mm is the edge');
  });

  test('warnings: fixed lenses far from the eyes; unknown maker age', () {
    expect(gate(ipd: 67).warnings, [StereoWarning.lensMismatch]);
    expect(gate(ipd: 66).warnings, isEmpty, reason: '4 mm is allowed');
    const noAge = ViewerProfile(
      id: 'n',
      name: 'n',
      lensSeparationMm: 62,
      screenToLensMm: 40,
      lensDistortion: [0, 0],
      ipdRangeMm: [55, 70],
      phoneWidthRangeCm: [12, 16],
      adjustableLenses: true,
    );
    final r = gate(v: noAge, age: 4);
    expect(r.ready, isTrue);
    expect(r.warnings, [StereoWarning.vendorAgeUnknown]);
  });

  test('built-in viewers round-trip and carry no unchecked age', () {
    for (final v in builtInViewers) {
      expect(ViewerProfile.fromJson(v.toJson()).toJson(), v.toJson());
      expect(v.vendorMinAgeYears, isNull);
      expect(v.ipdRangeMm[0], lessThan(v.ipdRangeMm[1]));
    }
    expect(viewerById('cardboard_v2')!.lensDistortion, [0.34, 0.55]);
    expect(viewerById('nope'), isNull);
  });
}
