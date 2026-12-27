/// Minimal semantic-version parsing for Kit range checks
/// (`common.schema.json#/$defs/semver` and `semverRange`).
///
/// Only the two range forms the schema allows are supported: a caret range
/// (`^1.2.0`) and an explicit half-open range (`>=1.2.0 <2.0.0`). Anything
/// else is a [FormatException]; the Kernel treats that as an invalid manifest.
library;

/// A parsed `MAJOR.MINOR.PATCH`.
final class Semver implements Comparable<Semver> {
  /// Creates a version.
  const Semver(this.major, this.minor, this.patch);

  /// Parses `1.2.3`.
  factory Semver.parse(String s) {
    final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(s.trim());
    if (m == null) throw FormatException('not a semver', s);
    return Semver(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }

  /// Major component.
  final int major;

  /// Minor component.
  final int minor;

  /// Patch component.
  final int patch;

  @override
  int compareTo(Semver other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  @override
  bool operator ==(Object other) => other is Semver && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}

/// A half-open range `[min, max)`.
final class SemverRange {
  /// Creates a range.
  const SemverRange(this.min, this.max);

  /// Parses `^1.2.0` (meaning `>=1.2.0 <2.0.0`; for major 0, `<0.(minor+1).0`)
  /// or `>=1.2.0 <2.0.0`.
  factory SemverRange.parse(String s) {
    final t = s.trim();
    if (t.startsWith('^')) {
      final v = Semver.parse(t.substring(1));
      final max =
          v.major == 0 ? Semver(0, v.minor + 1, 0) : Semver(v.major + 1, 0, 0);
      return SemverRange(v, max);
    }
    final m = RegExp(r'^>=(\S+)\s+<(\S+)$').firstMatch(t);
    if (m == null) throw FormatException('not a semver range', s);
    return SemverRange(Semver.parse(m[1]!), Semver.parse(m[2]!));
  }

  /// Inclusive lower bound.
  final Semver min;

  /// Exclusive upper bound.
  final Semver max;

  /// True if [v] lies in the range.
  bool allows(Semver v) => v.compareTo(min) >= 0 && v.compareTo(max) < 0;

  @override
  String toString() => '>=$min <$max';
}
