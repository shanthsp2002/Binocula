# Stereo Viewer (`f8_stereo`)

Side-by-side split-stereo display mode for cardboard viewers and headsets, as an alternative to anaglyph glasses.

Status: Dart logic built, tested and integrated with the Core kernel (see `docs/gates/F8.md`). The engines' `splitStereo` shader path, the alignment and IPD-measurement screens, and confirmed viewer age guidance arrive with the app shell and the product; standalone headsets are a later target.

| Field | Value |
|---|---|
| Extension points | displayMode, capabilityProvider, uiFlow, uiSlotParentSettings |
| Publishes | none |
| Subscribes | none |
| Stages | none |
| Provides | splitStereoEncoder (the `DisplayModeEncoder` for `splitStereo`) |
| Requires | none |
| Network | False |
| Camera | False |
| Stores personal data | True (the child's interpupillary distance) |
| Child facing | True (the child wears the viewer) |
| Storage schema | 1: key-value `viewerId`, `childIpdMm`, `clinicianAllowsSmallIpd` |

## Modules

| File | What it does |
|---|---|
| `lib/f8_stereo.dart` | Entry point: manifest, the display-mode encoder, viewer and IPD settings, `check` and `setup` for the shell, settings status |
| `lib/src/viewers.dart` | `ViewerProfile` (lens separation, screen-to-lens, distortion, IPD and phone ranges, maker's age) and the built-in viewers |
| `lib/src/gate.dart` | `checkStereoGate`: the headset safety gate (S6) and the block rules |
| `lib/src/layout.dart` | Split-stereo layout and distortion maths mirroring the render reference; alignment targets; the encoder JSON |

## Rules it keeps

- **Gate before mode.** Therapy runs in the viewer only when: a viewer is chosen; the child's IPD is entered and inside the viewer's range; the IPD is at least 52 mm (the smallest the headset trials studied) unless the clinician opts in; the phone fits the viewer; each half of the screen reaches the lens; and the maker's minimum age is met. Unknown maker guidance is a warning until the product team enters it.
- **Lenses, not eyes, set the shift.** The encoder's `ipdPx` is the viewer's lens separation in pixels, so each half-image sits under its lens; a fixed-lens viewer more than 4 mm from the child's eyes warns the parent to adjust or change it.
- **Geometry at the lens distance.** The Core sizes masks and blur for the viewer's apparent viewing distance (`DeviceGeometry.inViewer`), and the flat-screen distance range no longer applies.
- **Shorter blocks.** At most 15 minutes continuous in the viewer, then a 5-minute break; the shell plans blocks with these.
- **Fallback is anaglyph.** Without a viewer the Core serves no encoder and the engine refuses to start in the mode; the kill switch removes the mode at once.

Exit gate: the generic feature gate in the design document, section 11.5, plus the additions in section 6: IPD gate and comfort check.
