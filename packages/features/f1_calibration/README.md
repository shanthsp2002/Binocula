# Calibration (`f1_calibration`)

Guides the parent through glasses, anaglyph crosstalk and physical screen-size calibration so therapy geometry and colour separation are correct on this device.

Status: Dart logic complete and tested (`docs/gates/F1.md`); the Flutter screens (Parent Settings card and the calibration wizard) are built in the app.

| Field | Value |
|---|---|
| Extension points | capabilityProvider, uiFlow, uiSlotParentSettings, eventPublish |
| Publishes | CalibrationUpdated |
| Subscribes | none |
| Stages | none |
| Provides | calibrationMatrix (`CalibrationMatrixProvider`) |
| Requires | none |
| Network | False |
| Camera | False |
| Stores personal data | False |
| Child facing | False |
| Storage schema | 1: key-value records `calibration:<device>:<glasses>` and `current:<device>` |

## How it works

1. **Glasses.** The parent picks a model from `glassesCatalogue`; the model fixes which eye is behind the red filter.
2. **Crosstalk.** Through the red filter the parent taps the faintest visible green patch, then blue; through the other filter, the faintest red patch. Each answer becomes a leak fraction (`crosstalk.dart`, `leakFromThreshold`), and the three leaks give the 3x3 compensation matrix the encoder multiplies every frame by. An optional verification pass repeats the patches through the matrix and records the residual as `measuredCrosstalk`.
3. **Brightness.** The parent accepts the Core's target or adjusts it, floor 10 percent.
4. **Screen size.** The parent matches an outline to a bank card (ISO ID-1, 85.60 mm wide); the outline width gives pixels per centimetre. Within 3 percent of the platform's report the report is confirmed, otherwise the measured value replaces it.
5. **Distance.** The target viewing distance is illustrated and acknowledged.

The record is stored per device and glasses, the `calibrationMatrix` provider updates, and `CalibrationUpdated` is published to the ledger.

## For the app

```dart
final f1 = F1CalibrationFeature(deviceId: deviceGeometry.deviceId);
// ... kernel.loadFeatures([f1, ...]); await f1.ready();
final flow = f1.startCalibration(
  platformPxPerCm: deviceGeometry.platformReportedPxPerCm,
  defaultBrightnessFraction: deviceGeometry.brightnessTargetFraction,
  targetDistanceCm: geometryService.distanceCm,
);
// drive flow.step / flow.patchColors() / flow.submit*() from the wizard screens
final record = await f1.complete(flow);
```

Consumers read `kernel.capabilities.resolve<CalibrationMatrixProvider>(Capability.calibrationMatrix)`: `current` for the matrix, `calibration` for filters, brightness and `measuredPxPerCm`.

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions listed for this feature in section 6.
