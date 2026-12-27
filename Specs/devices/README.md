# Device display profiles

Every screen-size decision in Binocula is a stored number, derived from physical device data and the therapy constants, never a runtime guess. This folder is the single source of truth.

| File | Role | Edited by |
|---|---|---|
| `therapy_geometry.json` | Therapy constants in degrees of visual angle, centimetres and nits: viewing distances, field limits, mask and blur sizes, contrast range, luminance band, anaglyph defaults, frame-rate tiers | Clinician and engineering review; version bumped on change |
| `devices.csv` | Known devices: diagonal, resolution, refresh rate, peak brightness, performance tier | Engineering; add a row per new device |
| `display_profiles.json` | **Generated.** Per-device numbers used by the app at runtime | Never by hand; run the generator |
| `display_profiles.schema.json` | JSON Schema for the generated file | Engineering |
| `../../tools/devices/generate_profiles.py` | The generator; `--check` fails CI when the output is stale | Engineering |

## Why degrees

Amblyopia therapy acts on the retina, and the retina sees angles, not pixels. A 3 degree mask blob must be 3 degrees whether it is drawn on a 6.1 inch phone at 35 cm or a 12.9 inch tablet at 50 cm. So every therapy parameter is stored in degrees and converted to pixels per device per distance.

## Formulas

| Quantity | Formula |
|---|---|
| Pixels per inch | `ppi = sqrt(widthPx^2 + heightPx^2) / diagonalInches` |
| Pixels per centimetre | `pxPerCm = ppi / 2.54` |
| Physical width | `widthCm = landscapeWidthPx / pxPerCm` |
| Pixels per degree at distance d | `pxPerDeg = pxPerCm * 2 * d * tan(0.5 deg)` |
| Visual angle of a length L at distance d | `fieldDeg = 2 * atan(L / (2 d))` |
| Pixel size of a feature given in degrees | `featurePx = featureDeg * pxPerDeg` |
| Closest allowed distance | `max( widthCm / (2 tan(maxFieldDeg / 2)),  minFeaturePx / (pxPerCm * 2 tan(0.5 deg) * featureDeg) )` |
| Farthest allowed distance | `min( widthCm / (2 tan(minFieldDeg / 2)),  maxFeaturePx / (pxPerCm * 2 tan(0.5 deg) * featureDeg) )` |
| Brightness fraction for a target luminance | `targetNits / deviceMaxNits`, clamped to 1 |

Direction of the bounds matters: moving the screen **away** makes the field of view smaller but makes one degree cover **more** pixels. So the minimum field sets the farthest distance, and the minimum feature size in pixels sets the closest distance.

## Worked example: iPhone 12 (6.1 inch, 1170 x 2532, phone default distance 35 cm)

```
ppi      = sqrt(1170^2 + 2532^2) / 6.1            = 457.2
pxPerCm  = 457.2 / 2.54                           = 180.0
widthCm  = 2532 / 180.0                           = 14.07
pxPerDeg = 180.0 * 2 * 35 * tan(0.5 deg)          = 109.97
hfov     = 2 * atan(14.07 / 70)                   = 22.7 deg
maskPx   = 3.0 deg * 109.97                       = 329.9 px
blurPx   = 2.5 deg * 109.97                       = 274.9 px
closest  = max(14.07 / (2 tan 22.5 deg), 24 / (180 * 2 tan 0.5 deg * 3))  = max(17.0, 2.5)  = 17.0 cm
farthest = min(14.07 / (2 tan 9 deg),   600 / (180 * 2 tan 0.5 deg * 3))  = min(44.4, 63.6) = 44.4 cm
```

The default of 35 cm lies inside [17.0, 44.4], so therapy is allowed. The 15 percent tolerance band the app nudges the child back into is [29.8, 40.3] cm.

## Runtime rules

1. **Known device:** look up the profile by model identifier and use its numbers. If the platform-reported pixels per centimetre differ from the profile by more than 3 percent, trust the profile and log the discrepancy.
2. **Unknown device:** compute the same values from the platform-reported pixels per centimetre and the form-factor default distance, mark `confirmedByUser = false`, and require F1 (Display and Distance Calibration) to confirm the physical screen size with the credit-card overlay before the first session. Store the result as a local profile.
3. **Live distance (F4 present):** recompute `pxPerDeg`, mask and blur pixel sizes from the smoothed measured distance; if the child leaves the allowed range for more than 5 seconds, show the distance nudge; if outside for 30 seconds, pause and count nothing.
4. **Refusal:** if `therapyAllowed` is false, therapy mode does not start and the parent sees the reason in plain words. Parent and clinician screens still work on any device.

## Changing a number

1. Edit `therapy_geometry.json` (bump `version`) or add a row to `devices.csv`.
2. Run `python3 tools/devices/generate_profiles.py`.
3. Read the console table: any `NO` row is a device that will refuse therapy; make sure that is intended.
4. Commit all three files together. CI runs `--check` and fails on a stale output.

## Status of the constants

The mask coverage, feature size, blur radius and luminance band are informed estimates from secondary descriptions of Luminopia One and CureSight and from the PEDIG Dig Rush protocol. They are deliberately exposed as data so an orthoptist can change them without a code change, and so a future study can compare settings from the logged values. Review by a clinician is a Core exit-gate requirement.
