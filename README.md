# Binocula

A home dichoptic therapy app for children with amblyopia, for Android and iOS phones and tablets. It plays children's video so that the weak eye sees the picture at full contrast and the strong eye a reduced-contrast, partly masked version, logs every attentive second as the record of dose, and keeps a clinician in the loop.

Binocula is being built as a future Class II (US) and Class IIa (EU) software medical device. Nothing here makes an efficacy claim; see the research report for what the evidence supports.

## Where to start

| If you want to | Read |
|---|---|
| Understand why the app does what it does | `docs/amblyopia-app-requirements-research.md` |
| Understand how it is built | `docs/design/binocula-system-design.md` |
| See exactly how a frame is rendered | `Specs/render/RENDER.md` and `Specs/render/render_reference.py` |
| See how daily contrast is chosen | `Specs/contrast/RAMP.md` |
| See the data types | `Specs/schemas/README.md` |
| See the per-device screen numbers | `Specs/devices/README.md` |
| Write a plug-in feature | `Specs/kit/KIT-1.0.md`, then `tools/scaffold/new_feature.py` |
| Know the decisions and their reasons | `docs/adr/` |

## Layout

```
Specs/        the contracts: schemas, render and contrast specs with references and goldens, device profiles, Kit
packages/     Dart packages: binocula_kit (plug-in SDK), binocula_core, engine and camera plugins, features/
app/          the Flutter application (composition root)
tools/        generators and checks run by CI
docs/         research, design, ADRs, risk register, threat model, gate reports
```

## Building

Requirements: Dart 3.6 or later for the pure Dart packages; Flutter 3.27 or later for the app and plugins; Python 3.11 or later with `numpy`, `Pillow` and `jsonschema` for the spec tools.

```bash
dart pub get                      # resolves the workspace (kit, core, features)
dart analyze
dart test
python3 tools/check_all.py        # schemas, vectors, goldens, device profiles, dependency rules
```

The Flutter app and the native engine plugins are resolved separately with `flutter pub get` in their directories.

## Delivery order

Phase 0 (this repository state) froze the specifications. Phase 1 builds and gates the Core. Each feature then follows, one at a time, with its own gate. See the design document, section 2.
