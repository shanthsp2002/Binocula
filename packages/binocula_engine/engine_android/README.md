# engine_android

The Android implementation of `DichopticEngine`: Kotlin, OpenGL ES 3.0 and Media3 ExoPlayer.

Phase 1 fills this package, following the brief in `docs/briefs/native-engines.md`, capped at about 3,000 lines excluding shaders and tests (design section 5.4):

1. ExoPlayer rendering to a `SurfaceTexture` bound as an external OES texture (zero copy).
2. One GLES fragment pass implementing `Specs/render/RENDER.md` sections 3.8 to 8, with the mask sampled from the RG8 texture uploaded by Dart.
3. The optional stages `fixationBlur` (half-resolution separable Gaussian), `vignette` and `colorMatrix`, timed with `GL_EXT_disjoint_timer_query` where available and a CPU fallback estimate otherwise.
4. Presentation into the Flutter texture registry; locked 30 fps on tier-2 devices.
5. Per-second statistics and error reporting through the method and event channels defined in `binocula_engine`.
6. The test-only hooks `DichopticEngineTestHooks` (`loadStill`, `debugCaptureFrame`) for the golden harness in `binocula_engine/lib/golden_harness.dart`, compiled out of release builds.

Exit criteria: every case in `Specs/render/goldens/manifest.json` with `android` in `engines` renders within 2/255 per channel on the three Android reference devices; GPU time under 6 ms (tier 1) and 12 ms (tier 2) per frame.
