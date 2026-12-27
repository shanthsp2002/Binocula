/// Capability identifiers (KIT-1.0.md section 6).
///
/// A capability is a named service one feature provides and others, or the
/// Core, consume. Exactly one provider may be active per capability; the
/// Kernel resolves them after registration and disables a feature whose
/// required capabilities are unmet.
library;

/// Every capability in Kit 1.0. Names match
/// `feature_manifest.schema.json#/$defs/capability`.
enum Capability {
  /// Source of the prescription (F5); Core default is the local prescription.
  prescription,

  /// Face-present signal (F4); Core default is none.
  presence,

  /// Gaze samples (F4); Core default is none.
  gaze,

  /// Measured viewing distance (F4); Core default is the profile distance.
  distance,

  /// Anaglyph crosstalk-compensation matrix (F1); Core default is identity.
  calibrationMatrix,

  /// Licensed content catalogue (F7); Core default is local file import.
  contentLibrary,

  /// Clinician sync (F5); Core default is none.
  sync,

  /// May raise and clear safety pauses (F2, F5).
  safetyPauseSource,

  /// Home acuity check (F6); Core default is none.
  acuityCheck,

  /// Side-by-side stereo encoder (F8); Core default is none.
  splitStereoEncoder,
}
