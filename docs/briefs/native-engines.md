# Brief: the native Dichoptic Engines (iOS and Android)

Date: 28 December 2026. For: the two engineers or teams building `engine_ios` (Swift, Metal, AVFoundation) and `engine_android` (Kotlin, OpenGL ES 3.0, Media3 ExoPlayer). Scope: design sections 5.4 and 9, plan workstream B (`docs/design/app-shell-plan.md`).

Everything the engines must do is already specified and everything around them is already built and tested in Dart. This brief says what is yours, what is not, where the spec and the tests are, how the Dart side will call you, and what "done" means. Read `Specs/render/RENDER.md` next; it is the law for pixels.

## 1. What an engine is

One native component per platform that owns three things and nothing else:

1. **Decode**: the platform video player, delivering frames as GPU textures with no CPU copy.
2. **The shader chain**: RENDER.md sections 3.8 to 8, one fragment pass plus an optional blur, driven entirely by a JSON parameter set from Dart.
3. **Present**: into the Flutter texture the app composes, at the display refresh rate, or locked to 30 fps on tier-2 devices.

Plus the plumbing: per-second statistics, stage-budget timing, failure reports, lifecycle. Each engine is capped at about 3,000 lines excluding shaders and tests (design 5.4). If something is not decode, shader chain, present or stats, it belongs in Dart and probably already exists there.

## 2. What is not yours (already built and tested in Dart)

| Concern | Where it lives | What you receive |
|---|---|---|
| Mask generation (blobs, bars, patches, coverage, seeds) | `binocula_core` mask generator, bit-exact against the goldens | An RG8 texture upload per rotation (`uploadMask`) |
| Degrees to pixels, viewing distance, device profile | `binocula_core` geometry | Pixel values in the parameters (`radiusPx`, `sigmaPx`, `featherPx`, mask size) |
| Fellow-eye contrast level, daily ramp, clinician rules | `binocula_core` therapy engine and the shell | `fellowContrast` as a fraction |
| Cross-fade timing between masks | `binocula_core` session engine | `mask.crossFade` in `[0, 1]`, pushed per tick and per frame during a fade |
| Which stages are on and with what parameters | Features through the Kit, folded by the shell's driver | The `stages` object, complete, on every `setParams` |
| Anaglyph channel choice and crosstalk compensation | Core and F1 | `encoder.amblyopicChannel`, `encoder.calibrationMatrix` |
| Split-stereo layout and lens maths | F8 (`packages/features/f8_stereo/lib/src/layout.dart` is the reference implementation of RENDER.md 7.2) | `encoder.ipdPx`, `encoder.lensDistortion` |
| Dose counting, pausing, ending, interruptions | Core session engine and the shell coordinator | `play`, `pause`, and your statistics are consumed once a second |

Do not compute any of these in the engine. In particular, never generate a mask, never choose a contrast, never decide a stage is on except by dropping it for budget.

## 3. The contract

The Dart interface is `packages/binocula_engine/lib/binocula_engine.dart` (`DichopticEngine`). The shell adapts it one to one (`app/binocula/lib/src/adapters.dart`). Calls, in the order a session makes them:

| Call | What the engine does |
|---|---|
| `createTexture(widthPx, heightPx)` | Creates the output surface at the therapy viewport size in physical pixels and returns its Flutter texture id. Once per session, before `load`. |
| `load(ContentSource)` | Opens a local file (Phase 1) or an HLS or DASH URL (F7, later; DRM later still). Resolves when the first frame is decodable. |
| `uploadMask(rg8Bytes, widthPx, heightPx)` | Creates a two-channel 8-bit texture (`MTLPixelFormat.rg8Unorm`, `GL_RG8`) of the viewport size from interleaved bytes `R = A, G = B` (RENDER.md 3.1) and returns an integer handle. The Core uploads one mask at start and one per rotation (every `rotationSeconds`, 30 by default). Keep the two most recent handles the parameters refer to and release older ones. |
| `setParams(json)` | Replaces the whole parameter set. Validates against `Specs/schemas/engine_params.schema.json` in debug builds. Cheap: called once a second, per frame during a cross-fade (about half a second per rotation), and whenever a feature changes a stage (F4 moves the blur centre at up to 30 Hz). Never allocate in this call. |
| `play` / `pause` / `seek` | The player. Pause keeps the last frame on screen. |
| `events` | `EngineStats` once a second; `EngineStageDropped` once per drop; `EngineFailure`; `EngineEnded` when the content finishes. |
| `dispose` | Releases decoder, textures and threads. Called at the end of every block. |

### 3.1 The parameter set

`engine_params.schema.json`, in words:

- `amblyopicEye`, `fellowContrast` (fraction), `meanLuminanceWindowFrames` (1 to 120; goldens use 1), `targetFps` (30 or 60), optional `brightnessFraction`.
- `mask { textureId, previousTextureId?, widthPx, heightPx, crossFade }`. Effective mask is `mix(previous, current, crossFade)`; with no previous, the current mask alone.
- `encoder`: `{ type: anaglyph, amblyopicChannel: red|cyan, calibrationMatrix: 9 numbers row-major }` or `{ type: splitStereo, ipdPx, lensDistortion: [k1, k2] }`.
- `stages { fixationBlur?, vignette?, colorMatrix? }`, each with `enabled` and `budgetMs`. A stage absent from the object is off. A stage present with `enabled: false` is off. The shell sends `enabled: false` for a stage you dropped, so you never see a request to turn a dropped stage back on within a session.

### 3.2 Statistics

Once a second, on a steady timer independent of frame delivery:

- `positionMs`: player position. The Core counts dose from this once-a-second report, so it must arrive while playing even if frames stall.
- `frameTimeP95Ms`: 95th percentile of present-to-present interval over the last second.
- `droppedFrames`: presentations missed in the last second (a vsync with no new frame while playing, or a decoded frame never presented).

### 3.3 Stage budgets and drops

Each stage carries `budgetMs`. Measure the stage's GPU time per frame (`MTLCounterSampleBuffer`; `GL_EXT_disjoint_timer_query`, with a CPU estimate as fallback where the extension is missing). When a stage exceeds its budget for 60 consecutive frames (RENDER.md 6): disable it, keep rendering, and emit `EngineStageDropped { stageId, measuredMs, budgetMs }` once. The Dart side ledgers the drop, tells the feature through `isActive`, and keeps the stage off for the rest of the session. Budgets today: `fixationBlur` 2 ms (tier 1) and dropped over 4 ms (tier 2); `vignette` and `colorMatrix` 0.5 ms.

### 3.4 Failures

`EngineFailure { code, message, fatal }`. Non-fatal (a recoverable decoder hiccup) is logged; fatal (decoder dead, GPU context lost without recovery) ends the block as `engineError`. Use short stable codes (`decoder`, `gpu_lost`, `texture_alloc`, `io`); the message goes to the parent's diagnostic log.

## 4. The pipeline, step by step

Follow RENDER.md; this is the map.

1. **Acquire** (design 5.4 step 1). iOS: `AVPlayerItemVideoOutput` with `CVMetalTextureCache`; take the pixel buffer for the display link's host time, wrap it as a Metal texture, no copy. Android: ExoPlayer to a `SurfaceTexture` bound as `GL_TEXTURE_EXTERNAL_OES`; `updateTexImage` on your GL thread per frame. Decoded frames are 8-bit; treat them as sRGB values in `[0, 1]` with no linearisation (RENDER.md 2; recorded as an open item, do not "fix" it).
2. **Mean luma** (RENDER.md 4). Running mean of `luma(src)` over `meanLuminanceWindowFrames` frames. Compute it from the previous frame's reduction so the current frame costs no extra pass (RENDER.md 10). A small mip or a 1x1 reduction of the source is enough.
3. **Contrast and composition** (RENDER.md 4 and 5). `fellowFull = grey + fellowContrast (src - grey)`; `amblyopicImage = mix(src, grey3, B)`, `fellowImage = mix(fellowFull, grey3, A)` with `A`, `B` the mask's R and G after the cross-fade mix.
4. **Stages** (RENDER.md 6), in order: `fixationBlur` on the fellow image only (half-resolution separable Gaussian and bilinear upsample is permitted and stays within tolerance for the default sigma), `vignette` on both, `colorMatrix` on both.
5. **Encode** (RENDER.md 7). `anaglyph`: luma of each eye into the right channels, then the calibration matrix, clamp. `splitStereo`: left and right halves, aspect-preserving fit with grey letterbox, `ipdPx / 2` outward shift, optional Brown-Conrady resample. Which image goes to which half follows `amblyopicEye`.
6. **Output** (RENDER.md 8). Round to 8 bits. Present every refresh (tier 1) or every second refresh (tier 2, `targetFps: 30`). Triple buffer. Never read the frame back to the CPU in production.

All of it is one fragment pass plus the blur. The mask is a texture sample. There is no reason for a second full-resolution pass.

## 5. Presenting into Flutter

The app composes the therapy view with a Flutter `Texture` widget and draws its ring and pause button over it. Impeller is on.

- **iOS**: implement `FlutterTexture`; render into an `IOSurface`-backed `CVPixelBuffer` (`kCVPixelFormatType_32BGRA`) wrapped as a Metal texture, and return it from `copyPixelBuffer`. Call `textureFrameAvailable` after each present. Zero copy end to end.
- **Android**: `TextureRegistry.SurfaceProducer` (preferred with Impeller) or `SurfaceTextureEntry`; render with EGL into its surface from your own GL thread. Keep the decoder's `SurfaceTexture` and the output surface on that one thread and context.

**The week-one spike** (design 14.4): before anything else, prove decode to shader to Flutter texture at a steady 60 fps for 30 minutes on an iPhone 12 and a Pixel 6a, with a trivial pass-through shader. Report frame time p95, GPU time and memory growth. If Android cannot hold it, the agreed fallback is a Platform View for playback with Flutter overlays; nothing in the contract changes.

## 6. Threads and lifecycle

- The Dart calls arrive on the platform main thread; return at once and do the work on your own threads. Nothing you do may block the UI thread during playback (design 9.2 rules).
- `setParams` is a struct copy into a double buffer the render thread reads at the next frame.
- `pause` stops presenting new frames and the stats keep coming (position unchanging). `play` resumes. The app handles background, lock and calls by calling `pause` and later `play` or `dispose`; you do not need to watch the app lifecycle yourself, but release the decoder's hardware session if the OS demands it and surface that as a non-fatal failure.
- Audio stays with the player; the shell holds volume in its band.
- `dispose` must leave nothing behind: a 30-minute block followed by dispose, repeated, must show memory growth under 10 MB (design 9.2).

## 7. Goldens: how you prove it

`Specs/render/goldens/manifest.json` lists 24 cases on a 320 by 180 frame: contrast levels, the three mask styles, hard edge, cyan channel, calibration matrix, two cross-fade points, three blur cases, vignette, colour matrix, all stages at once, noise and checker inputs, three split-stereo cases, and a second seed. Each case names its input PNG, the expected mask PNG, the expected output PNG, and the tolerance: **2 of 255 per channel on device, 4 on emulators**, every pixel.

Use the **expected mask PNG** as your uploaded mask (it is the Core's bit-exact output; you are testing the shader, not the generator). The manifest's parameter names are the Python reference's; map them:

| Manifest | `engine_params` |
|---|---|
| `amblyopic_eye`, `amblyopic_channel` | `amblyopicEye`, `encoder.amblyopicChannel` |
| `fellow_contrast` | `fellowContrast` (`meanLuminanceWindowFrames: 1`) |
| `calibration` (9 numbers) | `encoder.calibrationMatrix` |
| `cross_fade`, `prevMask` | `mask.crossFade`, `mask.previousTextureId` (upload the expected previous mask too) |
| `blur { center, radius_px, sigma_px, feather_px }` or null | `stages.fixationBlur { enabled: true, center: {x, y}, radiusPx, sigmaPx, featherPx, budgetMs: 2 }` or absent |
| `vignette` (number or null) | `stages.vignette { enabled: true, strength, budgetMs: 0.5 }` or absent |
| `color_matrix` (9 numbers or null) | `stages.colorMatrix { enabled: true, matrix, budgetMs: 0.5 }` or absent |
| `encoder`, `ipd_px`, `lens` | `encoder.type`; for `splitStereo`, `ipdPx` and `lensDistortion` |

Build the harness as a Flutter integration test under `packages/binocula_engine/example` that runs on a device: for each case, feed the input PNG as a single still frame, upload the mask(s), set the parameters, render one frame, capture it, compare. Production has no read-back, so the Dart interface carries two test-only hooks in `DichopticEngineTestHooks`, separate from `DichopticEngine`: `loadStill(pngBytes)` in place of `load`, and `debugCaptureFrame()` returning the presented RGBA. Implement both on each platform and compile them out of release builds. The Dart half of the harness already exists in `packages/binocula_engine/lib/golden_harness.dart`: it parses the manifest, produces the schema-valid parameter map for each case (the table above, as code, tested in CI), converts the expected mask image to RG8, compares frames under the section 9 rule, and runs a case end to end through the hooks (`runGoldenCase`). The device test only has to decode PNGs and wire the engine in. Run the harness on the six reference devices (design 9.1) and in CI on an emulator and a simulator at the wider tolerance. `render_reference.py --check` is the oracle if a golden looks wrong; goldens are only ever regenerated deliberately with `--write` and a review.

## 8. Budgets you are measured against

From design 9.2, the engine's share:

| Metric | Tier 1 (iPhone 12, iPad 9th gen, Pixel 6a, Galaxy Tab S6 Lite 2022) | Tier 2 (iPhone 8 Plus, Galaxy A14, Redmi Note 10) |
|---|---|---|
| Frame time p95 in playback | under 16.7 ms, zero hitches over 100 ms in 30 minutes | under 33 ms at locked 30 fps |
| Engine GPU time per frame, Core pipeline | under 6 ms | under 12 ms |
| `fixationBlur` | under 2 ms | dropped over 4 ms |
| Memory in playback | under 250 MB, growth under 10 MB in 30 minutes | under 200 MB |
| Battery, 30-minute block, no camera | under 12 percent | under 15 percent |
| Tap to video playing, local file | under 1.5 s | under 2.5 s |

Stages are dropped before frame rate. On tier 2 the lock to 30 fps is the design's answer to judder; do not try to hold 60 there.

## 9. Deliverables and order

1. **Spike report** (week 1): the zero-copy path on both devices with numbers, and a go or fallback decision for Android.
2. **Pass-through engine** on both platforms behind the full `DichopticEngine` contract, with `createTexture`, `load`, `play`, `pause`, `seek`, `dispose`, stats and the harness scaffold. The Dart shell and Core can drive this end to end already; a block will run and ledger dose with the picture unprocessed.
3. **Core pipeline**: mask, contrast, composition, anaglyph with calibration, cross-fade. Goldens 01 to 12, 19, 20, 24 green on device.
4. **Stages with timers and drops**: goldens 13 to 18 green; drop behaviour verified by forcing a tiny budget.
5. **Split stereo**: goldens 21 to 23 green.
6. **Tier-2 lock, budgets measured**, the 30-minute soak with memory and battery numbers, on all six devices.
7. **Hand-over**: README per platform package updated with the measured numbers, known deviations from RENDER.md (there should be none), and the device matrix results, for the Core gate (design 11.4).

Order 3 to 5 may interleave across the two platforms, but neither platform skips a golden the manifest assigns to it.

## 10. Definition of done

- Every manifest case assigned to the platform renders within tolerance on its three reference devices and at the wider tolerance in CI.
- Budgets in section 8 met and recorded.
- A full therapy block runs end to end from the Dart shell on a device, with F4's blur moving and a forced stage drop ledgered.
- No pixel data crosses to Dart outside the test hooks; no mask, contrast or stage decision is made in the engine.
- Line count within the cap; shaders and tests excluded.
- No third-party analytics or crash SDKs; platform crash reporting only.

## 11. Questions to settle early with the Dart side

- **Viewport size changes** (rotation, split view on iPad): the Core treats a size change as a new block today. Confirm, so the engine never needs to resize a live session.
- **HDR and wide-gamut content**: RENDER.md assumes 8-bit sRGB. Decide to tone-map at the player or refuse such files at import.
- **Frame-rate conversion**: 24 fps content on a 60 Hz panel repeats frames; the stats should count that as presented, not dropped. Agree the definition before the soak.
