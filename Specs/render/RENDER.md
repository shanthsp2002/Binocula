# Dichoptic render specification

Version 1.0.0. Implements design sections 5.4 (Dichoptic Engine) and D3 (stage catalogue), and requirements D1, D2, D4, D5, D7.

## 1. Purpose and scope

This document defines, pixel by pixel, how one decoded video frame becomes the image on screen. It is the single description that the Metal engine (iPhone, iPad), the OpenGL ES engine (Android), the Dart mask generator and the Python CPU reference all implement. The CPU reference (`render_reference.py`) produces golden images; each engine must reproduce them within the tolerance in section 9, and the Dart mask generator must reproduce the mask goldens exactly.

Out of scope: video decoding, audio, brightness control of the panel, and the user interface drawn over the video.

## 2. Conventions

- **Coordinates.** The therapy viewport is landscape, `W` by `H` pixels. Pixel `(x, y)` has `x` in `[0, W)` left to right and `y` in `[0, H)` top to bottom. Sample positions are pixel centres `(x + 0.5, y + 0.5)`.
- **Colour.** Source frames are 8-bit sRGB. Version 1 performs all arithmetic directly on the gamma-encoded values scaled to `[0, 1]` (no linearisation). This is a deliberate simplification that matches how published dichoptic tools behaved and keeps the shader cheap; it is recorded in the risk register as a candidate for revision after clinical review.
- **Luma.** `luma(c) = 0.2126 R + 0.7152 G + 0.0722 B` on the `[0, 1]` values (Rec. 709 coefficients applied to gamma-encoded values).
- **Precision.** Intermediate values are 32-bit floats. The final output is rounded to the nearest 8-bit integer after clamping to `[0, 1]`.
- **Eyes.** `amblyopicEye` is `left` or `right`. The *fellow* eye is the other one. The engine receives `amblyopicChannel` (`red` or `cyan`), already derived by the Core from `amblyopicEye` and the glasses model's left and right filters.
- **mix.** `mix(a, b, t) = a + (b - a) t`, component-wise.
- **smoothstep.** `smoothstep(e0, e1, x)` with `e0 <= e1`: `t = clamp((x - e0) / (e1 - e0), 0, 1)`; result `t * t * (3 - 2 t)`. When `e0 == e1` the result is `0` for `x < e0` and `1` otherwise (a hard step).
- **inside.** `inside(r, s, d) = 1 - smoothstep(r - s/2, r + s/2, d)`: a soft indicator that distance `d` is within radius `r`, with soft edge width `s`. It is `1` for `d <= r - s/2`, `0` for `d >= r + s/2`, and with `s = 0` a hard edge (`1` for `d < r`).

## 3. Mask generation (Dart Core, uploaded as a texture)

Masks are generated on the CPU in the Dart Core from a 32-bit seed and uploaded to the engine as a two-channel texture sized to the viewport. The engine never generates masks. Keeping the algorithm in one portable place is what makes two native engines behave as one.

### 3.1 Semantics

The mask is two fields `A(x, y)` and `B(x, y)` in `[0, 1]`, stored in the red and green channels of an RG8 texture (value / 255).

- `A` marks the region shown **only to the amblyopic eye** (the fellow eye sees neutral grey there).
- `B` marks the region shown **only to the fellow eye** (the amblyopic eye sees neutral grey there).
- Where both are 0, both eyes see the picture (the fellow eye at reduced contrast).
- `A` and `B` never overlap above 0.5.

Each eye therefore has holes that only the other eye can fill, which forces binocular combination, while the fellow eye stays engaged with most of the picture. `coverageFraction` (`c`, default 0.25) is the target fraction of the viewport covered by `A` and, separately, by `B`; with the default each eye sees about 75 percent of the picture and 50 percent is seen by both.

### 3.2 Pseudo-random generator

`xorshift32`, state is an unsigned 32-bit integer:

```
seed == 0  ->  state = 0x9E3779B9   else  state = seed
next(): state ^= state << 13; state ^= state >> 17; state ^= state << 5   (all mod 2^32)
        return state
rand(): next() / 4294967296.0        (in [0, 1))
```

All random draws happen in the order written in the algorithms below. Implementations must draw exactly the same sequence, including draws for rejected candidates.

### 3.3 Parameters (pixels, converted from degrees by the Core)

| Symbol | Source | Meaning |
|---|---|---|
| `f` | `featureSizeDeg * pxPerDeg` | Feature size (blob diameter, bar width, patch side) |
| `s` | `softEdgeDeg * pxPerDeg` | Soft edge width |
| `c` | `coverageFraction` | Target coverage of each region |
| `style` | `blobs`, `bars`, `patches` | Chosen by the Core per rotation from `styles` by `next() mod len(styles)` |

### 3.4 Coverage measurement

`coverage(F) = count(F >= 0.5) / (W * H)`.

### 3.5 Blobs

```
r = f / 2
A = zeros;  attempts = 0
while coverage(A) < c and attempts < 4096:
    cx = rand() * W;  cy = rand() * H;  attempts += 1
    d  = distance from each pixel centre to (cx, cy)
    blob = inside(r, s, d)                            # 1 inside the blob
    A = max(A, blob)
B = zeros;  attempts = 0
while coverage(B) < c and attempts < 4096:
    cx = rand() * W;  cy = rand() * H;  attempts += 1
    blob as above
    if any(blob >= 0.5 and A >= 0.5): continue         # reject overlap, draws consumed
    B = max(B, blob)
```

### 3.6 Bars

```
vertical = rand() < 0.5
period = f / c                                        # bar width f covers fraction c
phase  = rand() * period
u = x + 0.5 if vertical else y + 0.5                  # pixel centre coordinate along the bar axis
dA = | ((u - phase + period/2) mod period) - period/2 |              # distance to nearest A bar centre
dB = | ((u - phase) mod period) - period/2 |                         # B bars sit half a period from A bars
A = inside(f/2, s, dA)
B = inside(f/2, s, dB)
```

With `c <= 0.5` the two bar families never overlap. `mod` is the floored modulo (result in `[0, period)`).

### 3.7 Patches

Same as blobs but with axis-aligned squares: `d = max(|px - cx|, |py - cy|)` (Chebyshev distance) and half-side `r = f / 2`.

### 3.8 Cross-fade

During a rotation the engine receives the previous and the new texture and a `crossFade` value in `[0, 1]`; the effective mask is `mix(previous, new, crossFade)` per channel. The Core drives `crossFade` from 0 to 1 linearly over `crossFadeSeconds`.

## 4. Fellow-eye contrast

```
grey   = meanLuma                                      # scalar, see below
fellowFull = grey + fellowContrast * (src - grey)       # per channel; fellowContrast in [0, 1]
```

`meanLuma` is the mean of `luma(src)` over the last `meanLuminanceWindowFrames` frames (a running mean the engine keeps). Reducing contrast toward the mean, rather than toward black, keeps the fellow-eye image at the same average brightness as the amblyopic-eye image so neither eye is dimmer. Golden tests use a window of 1 frame.

## 5. Composition of the two eye images

```
amblyopicImage = mix(src,        grey3, B)              # holes where only the fellow eye sees
fellowImage    = mix(fellowFull, grey3, A)              # holes where only the amblyopic eye sees
```

`grey3` is `(grey, grey, grey)`.

## 6. Stage catalogue (optional, applied in this order)

All stages read `fellowImage` and `amblyopicImage` after section 5 and before section 7. Each stage has a GPU time budget declared in `engine_params`; an engine that exceeds the budget for 60 consecutive frames disables the stage and reports `StageDropped`.

### 6.1 fixationBlur (fellow eye only)

```
blurred = gaussianBlur(fellowImage, sigmaPx)            # separable, kernel radius ceil(3 sigma), edge clamp
d = distance from pixel centre to (center.x * W, center.y * H)
w = 1 - smoothstep(radiusPx - featherPx, radiusPx, d)   # 1 inside the disc, 0 outside the feather
fellowImage = mix(fellowImage, blurred, w)
```

Gaussian weights `g(i) = exp(-i^2 / (2 sigma^2))` for `i` in `[-k, k]`, `k = ceil(3 sigma)`, normalised to sum 1. Samples beyond the image edge use the nearest edge pixel. Engines may approximate the blur with a downsampled pyramid provided the golden tolerance holds.

### 6.2 vignette (both eyes)

```
n = distance from pixel centre to viewport centre, divided by half the viewport diagonal   # 0 centre, 1 corner
factor = 1 - strength * smoothstep(0.5, 1.0, n)
image *= factor
```

### 6.3 colorMatrix (both eyes)

`image = clamp(M * image)` with `M` the row-major 3x3 matrix applied to the RGB column vector. Intended for colour-vision accommodation; not used by default.

## 7. Encoding

### 7.1 anaglyph (Core)

The eye behind the red filter sees the red channel; the eye behind the cyan filter sees green and blue. Each eye's image is reduced to luma so that colour content cannot leak through the wrong filter.

```
la = luma(amblyopicImage);  lf = luma(fellowImage)
if amblyopicChannel == red:  out = (la, lf, lf)  else:  out = (lf, la, la)
out = clamp(calibrationMatrix * out)                     # crosstalk compensation from F1, identity by default
```

### 7.2 splitStereo (feature F8)

The viewport is split into left and right halves of `W/2` by `H`. The left eye's image goes in the left half and the right eye's image in the right half (which image is which eye follows `amblyopicEye`). Each image is scaled to fit its half preserving aspect ratio, centred, with grey letterbox bars. Optional Brown-Conrady radial distortion per half with coefficients `k1, k2` on coordinates normalised to the half's centre and half-height:

```
r2 = u^2 + v^2;  scale = 1 + k1 r2 + k2 r2^2;  sample at (u, v) * scale
```

`ipdPx` shifts each half's image centre outward by `ipdPx / 2` so that the optical centres match the viewer's lenses. Goldens cover `k1 = k2 = 0` and one distorted case.

## 8. Output

Round each channel to the nearest integer in `[0, 255]`. The result is presented at the display refresh rate; on tier-2 devices the engine presents every second refresh (locked 30 fps) rather than dropping frames irregularly.

## 9. Tolerance and golden tests

| Artifact | Producer | Comparison |
|---|---|---|
| Mask textures (`goldens/expected/*_mask.png`) | Dart Core | **Bit-exact** against the reference, because both are CPU code implementing section 3 |
| Output frames (`goldens/expected/*_out.png`) | Native engines | Every pixel within **2/255** per channel on device; **4/255** on emulators and simulators |

A frame fails if any pixel exceeds the tolerance. The manifest `goldens/manifest.json` lists every case with its parameters, input frame, expected outputs and which engines must pass it. `render_reference.py --check` regenerates everything in memory and fails if any stored golden differs by more than 0 (stale goldens must be regenerated deliberately with `--write`).

## 10. Performance notes for implementers

- The whole pipeline is one fragment pass plus the optional blur; the mask is a texture sample, not computation.
- Blur is the only expensive stage. Use a half-resolution separable Gaussian and bilinear upsample; this stays within the 2/255 tolerance for the default sigma.
- Keep `meanLuma` from the previous frame's reduction so the current frame needs no extra pass.
- Never read back the frame to the CPU.

## 11. Open items recorded in the risk register

- Arithmetic on gamma-encoded values (section 2).
- Coverage and feature-size defaults (`Specs/devices/therapy_geometry.json`) pending orthoptist review.
- Luma-only anaglyph loses colour; a colour-preserving anaglyph (for example Dubois) is a candidate stage once crosstalk calibration (F1) exists.
