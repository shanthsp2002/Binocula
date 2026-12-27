# ADR 0002: A small Core with features as leaf plug-ins

Date: 2026-12-27. Status: accepted.

## Context

The product will grow feature by feature over years, under regulatory scrutiny, and must stay fast and reliable while it does. Every added feature is a chance to slow the render path, corrupt the dose record, or leak data.

## Decision

The Core owns only playback, dose, storage, security and the plug-in contract. Every other capability is a feature package that depends on `binocula_kit` alone and attaches through a fixed set of extension points (`Specs/kit/KIT-1.0.md`). Features cannot write the ledger, see camera frames, read another feature's storage, use the network without declaring it, or run on the render thread. A failing feature is disabled; the session continues. GPU stages are a catalogue inside the engines that features parameterise, not code they ship.

## Consequences

- Adding a feature never changes Core code; it adds a package and a line in the app's feature list.
- Each feature is built, tested and gated on its own, behind a flag defaulting to off.
- The Kit must grow deliberately: a feature that needs a new extension point triggers a Kit minor release with tests, rather than reaching around the contract.
- The dependency lint (`tools/lint_deps`) and the Kernel enforce the same rules, so a violation fails in CI before it can fail at runtime.
