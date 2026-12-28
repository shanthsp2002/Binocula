/// Device geometry records: the viewer variant feature F8 asks for.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

void main() {
  test('inViewer fixes the distance and a 10 percent band', () {
    final profiles = DisplayProfiles.fromJson(
        readJson('Specs/devices/display_profiles.json'));
    final device = DeviceGeometry.fromProfile(profiles.byId('iphone_12')!,
        deviceId: 'dev_1',
        geometryVersion: '1.0.0',
        updatedAt: '2027-01-12T16:00:00.000Z');
    final v = device.inViewer(distanceCm: 4.0);
    expect(v.defaultDistanceCm, 4.0);
    expect(v.allowedDistanceCm, [closeTo(3.6, 1e-9), closeTo(4.4, 1e-9)]);
    expect(v.pxPerCm, device.pxPerCm);
    expect(v.landscapePx, device.landscapePx);
    expect(v.therapyAllowed, device.therapyAllowed);
    expect(v.toJson()['defaultDistanceCm'], 4.0);
    expect(() => device.inViewer(distanceCm: 0), throwsArgumentError);
  });
}
