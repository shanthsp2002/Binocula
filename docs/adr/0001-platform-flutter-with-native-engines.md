# ADR 0001: One Flutter app with two thin native dichoptic engines

Date: 2026-12-27. Status: accepted (pending the week-one spike in Phase 1).

## Context

Binocula must run on Android and iOS phones and tablets, process video frames on the GPU at the display refresh rate, track the child's face with the front camera, and feel instant to a four year old. Flutter's fragment shaders cannot sample a platform video texture, so the per-frame processing cannot be written once in Dart. Unity could do it in one codebase but costs 30 to 50 MB, starts slowly and is weak at forms and accessibility. Two fully native apps double every screen and every test forever.

## Decision

One Flutter application. The Core domain (kernel, therapy engine, geometry, ledger, store, security, scheduler) and all screens are Dart and run identically on both platforms. Exactly two things are native: the Dichoptic Engine (Swift and Metal; Kotlin and OpenGL ES 3) and the camera plugin. Both engines implement one written specification (`Specs/render/RENDER.md`) and are proven equivalent by golden images. Masks are generated in Dart and uploaded as textures so the GPU code stays trivial and single-sourced in behaviour.

## Consequences

- Two small native codebases (about 3,000 lines each) instead of one large one; drift is caught by goldens.
- Flutter's `Texture` widget composites the engine's output; the week-one spike must confirm zero-copy at 60 fps on a Pixel 6a and an iPhone 12. Fallback: a platform view for playback with Flutter overlays, which changes no contract.
- Games (F9) and standalone headsets (F8) may later justify a Unity or native target sharing the same specs.
