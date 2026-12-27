/// Persistence of calibrations in the feature's own key-value namespace.
///
/// Keys: `calibration:<deviceId>:<glassesId>` holds one record as JSON and
/// `current:<deviceId>` names the glasses in use, so a family with two pairs
/// can switch without recalibrating.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

/// Reads and writes calibration records.
final class CalibrationStore {
  /// Creates a store over the feature's [FeatureStore].
  const CalibrationStore(this.store);

  /// The namespaced store from the Kernel.
  final FeatureStore store;

  static String _recordKey(String deviceId, String glassesId) =>
      'calibration:$deviceId:$glassesId';
  static String _currentKey(String deviceId) => 'current:$deviceId';

  /// Saves [c] and makes it current for its device.
  Future<void> save(DisplayCalibration c) async {
    await store.set(
        _recordKey(c.deviceId, c.glassesModel), jsonEncode(c.toJson()));
    await store.set(_currentKey(c.deviceId), c.glassesModel);
  }

  /// The record for [deviceId] and [glassesId], or null.
  Future<DisplayCalibration?> load(String deviceId, String glassesId) async {
    final raw = await store.get(_recordKey(deviceId, glassesId));
    return raw == null
        ? null
        : DisplayCalibration.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  /// The current record for [deviceId], or null if none was ever saved.
  Future<DisplayCalibration?> loadCurrent(String deviceId) async {
    final glasses = await store.get(_currentKey(deviceId));
    return glasses == null ? null : load(deviceId, glasses);
  }

  /// Makes a previously saved glasses record current. Returns false if there
  /// is no such record.
  Future<bool> setCurrent(String deviceId, String glassesId) async {
    if (await load(deviceId, glassesId) == null) return false;
    await store.set(_currentKey(deviceId), glassesId);
    return true;
  }
}
