/// Display optics shared by the Core and features (`Specs/devices/README.md`):
/// the one formula that turns a screen's pixel density and a viewing
/// distance into pixels per degree of visual angle. The Core's geometry
/// uses it for therapy; F6 uses it to size optotypes at the test distance.
library;

import 'dart:math' as math;

const double _deg = math.pi / 180.0;

/// `pxPerDeg = pxPerCm * 2 * d * tan(0.5 deg)` at [distanceCm].
double pxPerDegAt(double pxPerCm, double distanceCm) =>
    pxPerCm * 2.0 * distanceCm * math.tan(0.5 * _deg);
