/// Binocula Core.
///
/// The Core owns five things and nothing else: the therapy engine (prescription,
/// session plan, contrast ramp, ticks), the geometry converter, the dose
/// ledger, local storage with security, and the kernel that loads plug-ins.
/// Everything else is a feature package that registers through
/// `package:binocula_kit`.
///
/// Phase 0 ships this library as a documented skeleton whose only executable
/// code is [coreVersion]; Phase 1 fills in each module in the order given in
/// the design document (store and security, ledger, geometry, therapy engine,
/// engines, session shell, kernel) with each module tested against the
/// specifications under `Specs/` before the next starts.
library;

export 'src/core_version.dart';
