# engine_ios

The Apple implementation of `DichopticEngine` for iPhone and iPad: Swift, Metal and AVFoundation.

Phase 1 fills this package; the brief is `docs/briefs/native-engines.md`. Its scope is deliberately capped at about 3,000 lines excluding shaders and tests (design section 5.4):

1. `AVPlayer` with `AVPlayerItemVideoOutput` and a `CVMetalTextureCache` for zero-copy frame acquisition.
2. One Metal render pass implementing `Specs/render/RENDER.md` sections 3.8 to 8, with the mask sampled from the RG8 texture uploaded by Dart.
3. The optional stages `fixationBlur` (half-resolution separable Gaussian), `vignette` and `colorMatrix`, each timed with `MTLCounterSampleBuffer` against its budget.
4. Presentation into the Flutter texture registry at the display refresh rate, locked to 30 fps on tier-2 devices.
5. Per-second statistics and error reporting through the method and event channels defined in `binocula_engine`.
6. The test-only hooks `DichopticEngineTestHooks` (`loadStill`, `debugCaptureFrame`) for the golden harness in `binocula_engine/lib/golden_harness.dart`, compiled out of release builds.

Exit criteria: every case in `Specs/render/goldens/manifest.json` with `ios` in `engines` renders within 2/255 per channel on the three Apple reference devices; GPU time under 6 ms per frame on iPad (9th generation).
