/// The capability registry (KIT-1.0.md section 6).
///
/// A capability is a named service. The Core supplies a default for some
/// (`prescription`, `distance`, `calibrationMatrix`, `contentLibrary`,
/// `safetyPauseSource`); a feature may provide one it declares, replacing
/// the default. Exactly one provider is active per capability; a second
/// feature registering the same one is disabled by the Kernel.
library;

import 'package:binocula_kit/binocula_kit.dart';

/// Who provides a capability.
enum ProviderKind {
  /// The Core default.
  core,

  /// An enabled feature.
  feature,
}

/// One active provider.
final class CapabilityProvider {
  /// Creates a provider record.
  const CapabilityProvider(
      {required this.kind, required this.ownerId, required this.impl});

  /// Core or feature.
  final ProviderKind kind;

  /// `core` or the feature id.
  final String ownerId;

  /// The implementation object. Its type is the capability's interface; the
  /// Kit fixes the interfaces per capability in its documentation and the
  /// consumer casts.
  final Object impl;
}

/// The registry.
final class CapabilityRegistry {
  /// Creates a registry holding the Core defaults.
  CapabilityRegistry(Map<Capability, Object> coreDefaults) {
    coreDefaults.forEach((c, impl) {
      _providers[c] = CapabilityProvider(
          kind: ProviderKind.core, ownerId: 'core', impl: impl);
    });
  }

  final Map<Capability, CapabilityProvider> _providers =
      <Capability, CapabilityProvider>{};

  /// The active provider, or null when nobody provides it.
  CapabilityProvider? providerOf(Capability c) => _providers[c];

  /// True if someone provides [c].
  bool has(Capability c) => _providers.containsKey(c);

  /// The implementation of [c] cast to [T], or null.
  T? resolve<T>(Capability c) => _providers[c]?.impl as T?;

  /// Registers [impl] from [featureId]. Throws [StateError] if another
  /// feature already provides [c]; a Core default is replaced silently.
  void provide(Capability c, String featureId, Object impl) {
    final existing = _providers[c];
    if (existing != null && existing.kind == ProviderKind.feature) {
      throw StateError(
          'capability ${c.name} already provided by ${existing.ownerId}');
    }
    _providers[c] = CapabilityProvider(
        kind: ProviderKind.feature, ownerId: featureId, impl: impl);
  }

  /// Removes every provider owned by [featureId], restoring the Core default
  /// where one exists.
  void revokeAll(String featureId, Map<Capability, Object> coreDefaults) {
    final owned = _providers.entries
        .where((e) => e.value.ownerId == featureId)
        .map((e) => e.key)
        .toList();
    for (final c in owned) {
      final d = coreDefaults[c];
      if (d == null) {
        _providers.remove(c);
      } else {
        _providers[c] = CapabilityProvider(
            kind: ProviderKind.core, ownerId: 'core', impl: d);
      }
    }
  }
}
