/// The `calibrationMatrix` capability provider registered with the Kernel.
///
/// Holds the current [DisplayCalibration] (defaults until the parent
/// calibrates) and notifies listeners on change. The Core reads the matrix,
/// filters, brightness and screen measurement from here when it builds a
/// session.
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

/// The provider.
final class CalibrationProvider implements CalibrationMatrixProvider {
  /// Creates a provider starting at [initial].
  CalibrationProvider(DisplayCalibration initial) : _calibration = initial;

  DisplayCalibration _calibration;
  final StreamController<Matrix3> _changes =
      StreamController<Matrix3>.broadcast();

  @override
  Matrix3 get current => _calibration.crosstalkMatrix;

  @override
  Stream<Matrix3> get changes => _changes.stream;

  @override
  DisplayCalibration get calibration => _calibration;

  /// Replaces the calibration and notifies listeners.
  void update(DisplayCalibration c) {
    _calibration = c;
    _changes.add(c.crosstalkMatrix);
  }

  /// Closes the change stream.
  Future<void> dispose() => _changes.close();
}
