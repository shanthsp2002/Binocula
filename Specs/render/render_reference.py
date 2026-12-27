#!/usr/bin/env python3
"""CPU reference implementation of the Binocula dichoptic render pipeline.

This module is the executable form of ``Specs/render/RENDER.md``. Every function
corresponds to a numbered section of that document and is written for clarity
over speed (NumPy, float32, no GPU). It has three uses:

* **Golden generation.** ``--write`` renders every case in ``build_cases()`` and
  stores the input frame, the mask texture and the output frame as PNG files under
  ``goldens/``, plus ``goldens/manifest.json`` describing each case.
* **Staleness check.** ``--check`` re-renders everything in memory and fails if any
  stored golden differs at all, so goldens can only change on purpose. CI runs this.
* **Engine comparison.** ``compare(expected_png, actual_png, tolerance)`` is the
  function the device test harness calls to judge a native engine's frame.

Dependencies: numpy, Pillow.

Usage:
    python3 Specs/render/render_reference.py --write
    python3 Specs/render/render_reference.py --check
"""
from __future__ import annotations

import json
import math
import pathlib
import sys
from dataclasses import dataclass, field, asdict
from typing import Any

import numpy as np
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
GOLDENS = HERE / "goldens"
INPUTS = GOLDENS / "inputs"
EXPECTED = GOLDENS / "expected"
MANIFEST = GOLDENS / "manifest.json"
SPEC_VERSION = "1.0.0"

# Golden frames are small so the repository stays light; the algorithms are
# resolution independent because every size is given in pixels by the caller.
W, H = 320, 180

LUMA = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)


# --------------------------------------------------------------------------- helpers (section 2)

def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    """Hermite smoothstep as defined in RENDER.md section 2, with e0 <= e1.

    Returns 0 for x <= e0, 1 for x >= e1 and a smooth ramp between. When
    e0 == e1 it is a hard step (0 below e0, 1 at or above), so a zero soft edge
    is valid. Shapes that need "1 inside, 0 outside" use ``1 - smoothstep``.
    """
    if e0 == e1:
        return (x >= e0).astype(np.float32)
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0).astype(np.float32)
    return t * t * (3.0 - 2.0 * t)


def inside(r: float, s: float, d: np.ndarray) -> np.ndarray:
    """Soft indicator of "distance d is inside radius r" with soft edge width s.

    Equals 1 for d <= r - s/2, 0 for d >= r + s/2 (section 3.5). With s = 0 it is
    a hard edge: 1 for d < r, 0 for d >= r.
    """
    return 1.0 - smoothstep(r - s / 2.0, r + s / 2.0, d)


def luma(img: np.ndarray) -> np.ndarray:
    """Rec. 709 luma of an (H, W, 3) float image in [0, 1]."""
    return img @ LUMA


def pixel_centres(w: int, h: int) -> tuple[np.ndarray, np.ndarray]:
    """Arrays of pixel-centre x and y coordinates, shape (h, w)."""
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    return xs + 0.5, ys + 0.5


# --------------------------------------------------------------------------- PRNG (section 3.2)

class XorShift32:
    """The xorshift32 generator every implementation must reproduce exactly."""

    def __init__(self, seed: int) -> None:
        self.state = 0x9E3779B9 if seed == 0 else (seed & 0xFFFFFFFF)

    def next(self) -> int:
        """Advance and return the new 32-bit state."""
        s = self.state
        s ^= (s << 13) & 0xFFFFFFFF
        s ^= s >> 17
        s ^= (s << 5) & 0xFFFFFFFF
        self.state = s & 0xFFFFFFFF
        return self.state

    def rand(self) -> float:
        """Uniform float in [0, 1) derived from ``next()``."""
        return self.next() / 4294967296.0


# --------------------------------------------------------------------------- mask (section 3)

@dataclass
class MaskParams:
    """Pixel-space mask parameters (section 3.3)."""
    style: str            # "blobs" | "bars" | "patches"
    feature_px: float     # f
    soft_px: float        # s
    coverage: float       # c
    seed: int


def coverage(field_: np.ndarray) -> float:
    """Fraction of pixels at or above 0.5 (section 3.4)."""
    return float(np.count_nonzero(field_ >= 0.5)) / field_.size


def _shape(xs, ys, cx, cy, r, s, chebyshev: bool) -> np.ndarray:
    """A single blob (Euclidean) or patch (Chebyshev) with soft edge, 1 inside."""
    if chebyshev:
        d = np.maximum(np.abs(xs - cx), np.abs(ys - cy))
    else:
        d = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2)
    return inside(r, s, d)


def generate_mask(p: MaskParams, w: int = W, h: int = H) -> np.ndarray:
    """Generate the two-channel mask (A, B) as an (h, w, 2) float array in [0, 1].

    Implements sections 3.5 to 3.7. The random draw order is normative: a Dart
    implementation that draws in a different order will not match the goldens.
    """
    rng = XorShift32(p.seed)
    xs, ys = pixel_centres(w, h)
    r, s, c = p.feature_px / 2.0, p.soft_px, p.coverage
    A = np.zeros((h, w), np.float32)
    B = np.zeros((h, w), np.float32)

    if p.style in ("blobs", "patches"):
        cheb = p.style == "patches"
        attempts = 0
        while coverage(A) < c and attempts < 4096:
            cx, cy = rng.rand() * w, rng.rand() * h
            attempts += 1
            A = np.maximum(A, _shape(xs, ys, cx, cy, r, s, cheb))
        attempts = 0
        while coverage(B) < c and attempts < 4096:
            cx, cy = rng.rand() * w, rng.rand() * h
            attempts += 1
            shape = _shape(xs, ys, cx, cy, r, s, cheb)
            if np.any((shape >= 0.5) & (A >= 0.5)):
                continue
            B = np.maximum(B, shape)
    elif p.style == "bars":
        vertical = rng.rand() < 0.5
        period = p.feature_px / c
        phase = rng.rand() * period
        u = xs if vertical else ys
        dA = np.abs(np.mod(u - phase + period / 2.0, period) - period / 2.0)
        dB = np.abs(np.mod(u - phase, period) - period / 2.0)
        A = inside(r, s, dA)
        B = inside(r, s, dB)
    else:
        raise ValueError(f"unknown mask style {p.style}")
    return np.dstack([A, B]).astype(np.float32)


def mask_to_png_array(mask: np.ndarray) -> np.ndarray:
    """Encode the (A, B) mask as an RGB8 image (R = A, G = B, B = 0) for storage."""
    out = np.zeros((mask.shape[0], mask.shape[1], 3), np.uint8)
    out[..., 0] = np.round(mask[..., 0] * 255).astype(np.uint8)
    out[..., 1] = np.round(mask[..., 1] * 255).astype(np.uint8)
    return out


def mask_from_png_array(arr: np.ndarray) -> np.ndarray:
    """Inverse of ``mask_to_png_array``: RGB8 array back to float (A, B)."""
    return np.dstack([arr[..., 0], arr[..., 1]]).astype(np.float32) / 255.0


# --------------------------------------------------------------------------- stages (sections 4 to 7)

@dataclass
class Blur:
    """fixationBlur parameters in pixels (section 6.1)."""
    center: tuple[float, float]   # normalised (x, y)
    radius_px: float
    sigma_px: float
    feather_px: float


@dataclass
class RenderParams:
    """Everything the render needs for one frame (mirrors engine_params.schema.json)."""
    amblyopic_channel: str = "red"            # "red" | "cyan" (anaglyph) ; for splitStereo use amblyopic_eye
    amblyopic_eye: str = "left"
    fellow_contrast: float = 0.2
    encoder: str = "anaglyph"                 # "anaglyph" | "splitStereo"
    calibration: list[float] = field(default_factory=lambda: [1, 0, 0, 0, 1, 0, 0, 0, 1])
    blur: Blur | None = None
    vignette: float | None = None             # strength
    color_matrix: list[float] | None = None
    cross_fade: float = 1.0                   # 1 = new mask only
    ipd_px: float = 0.0
    lens: tuple[float, float] = (0.0, 0.0)


def gaussian_blur(img: np.ndarray, sigma: float) -> np.ndarray:
    """Separable Gaussian blur with edge clamping (section 6.1)."""
    k = int(math.ceil(3 * sigma))
    i = np.arange(-k, k + 1, dtype=np.float32)
    g = np.exp(-(i ** 2) / (2 * sigma * sigma)).astype(np.float32)
    g /= g.sum()
    h, w, _ = img.shape
    padded = np.pad(img, ((0, 0), (k, k), (0, 0)), mode="edge")
    tmp = np.zeros_like(img)
    for j, wt in enumerate(g):
        tmp += wt * padded[:, j:j + w, :]
    padded = np.pad(tmp, ((k, k), (0, 0), (0, 0)), mode="edge")
    out = np.zeros_like(img)
    for j, wt in enumerate(g):
        out += wt * padded[j:j + h, :, :]
    return out


def apply_matrix(img: np.ndarray, m: list[float]) -> np.ndarray:
    """Multiply every RGB pixel by a row-major 3x3 matrix and clamp to [0, 1]."""
    M = np.array(m, dtype=np.float32).reshape(3, 3)
    return np.clip(img @ M.T, 0.0, 1.0)


def render(src8: np.ndarray, mask: np.ndarray, p: RenderParams,
           prev_mask: np.ndarray | None = None) -> np.ndarray:
    """Render one frame; returns the 8-bit output image (H, W, 3).

    ``src8`` is the decoded frame as uint8, ``mask`` the (A, B) field from
    ``generate_mask``. ``prev_mask`` with ``p.cross_fade`` implements section 3.8.
    The order of operations is exactly sections 3.8, 4, 5, 6.1, 6.2, 6.3, 7, 8.
    """
    src = src8.astype(np.float32) / 255.0
    h, w, _ = src.shape

    # 3.8 cross-fade between masks
    if prev_mask is not None:
        mask = prev_mask + (mask - prev_mask) * np.float32(p.cross_fade)
    A = mask[..., 0][..., None]
    B = mask[..., 1][..., None]

    # 4 fellow-eye contrast toward the mean luma (window = 1 frame for goldens)
    grey = np.float32(luma(src).mean())
    fellow_full = grey + np.float32(p.fellow_contrast) * (src - grey)

    # 5 composition
    grey3 = np.full_like(src, grey)
    amb = src + (grey3 - src) * B
    fel = fellow_full + (grey3 - fellow_full) * A

    # 6.1 fixation blur on the fellow eye
    if p.blur is not None:
        xs, ys = pixel_centres(w, h)
        cx, cy = p.blur.center[0] * w, p.blur.center[1] * h
        d = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2)
        wgt = 1.0 - smoothstep(p.blur.radius_px - p.blur.feather_px, p.blur.radius_px, d)
        fel = fel + (gaussian_blur(fel, p.blur.sigma_px) - fel) * wgt[..., None]

    # 6.2 vignette on both eyes
    if p.vignette is not None:
        xs, ys = pixel_centres(w, h)
        n = np.sqrt((xs - w / 2) ** 2 + (ys - h / 2) ** 2) / (0.5 * math.hypot(w, h))
        factor = (1.0 - p.vignette * smoothstep(0.5, 1.0, n))[..., None]
        amb, fel = amb * factor, fel * factor

    # 6.3 colour matrix on both eyes
    if p.color_matrix is not None:
        amb, fel = apply_matrix(amb, p.color_matrix), apply_matrix(fel, p.color_matrix)

    # 7 encoding
    if p.encoder == "anaglyph":
        la, lf = luma(amb), luma(fel)
        if p.amblyopic_channel == "red":
            out = np.dstack([la, lf, lf])
        else:
            out = np.dstack([lf, la, la])
        out = apply_matrix(out, p.calibration)
    elif p.encoder == "splitStereo":
        out = split_stereo(amb, fel, p, grey)
    else:
        raise ValueError(p.encoder)

    # 8 output
    return np.round(np.clip(out, 0.0, 1.0) * 255.0).astype(np.uint8)


def split_stereo(amb: np.ndarray, fel: np.ndarray, p: RenderParams, grey: float) -> np.ndarray:
    """Side-by-side encoder (section 7.2) with aspect-preserving fit and optional distortion."""
    h, w, _ = amb.shape
    half_w = w // 2
    left_img, right_img = (amb, fel) if p.amblyopic_eye == "left" else (fel, amb)
    out = np.full((h, w, 3), grey, np.float32)
    for idx, img in enumerate((left_img, right_img)):
        scale = min(half_w / w, h / h)              # fit the full frame into the half
        dw, dh = int(round(w * scale)), int(round(h * scale))
        ox = idx * half_w + (half_w - dw) // 2 + (-1 if idx == 0 else 1) * int(round(p.ipd_px / 2))
        oy = (h - dh) // 2
        # sample the source with optional Brown-Conrady distortion about the half's centre
        ys, xs = np.mgrid[0:dh, 0:dw].astype(np.float32)
        u = (xs + 0.5 - dw / 2) / (dh / 2)
        v = (ys + 0.5 - dh / 2) / (dh / 2)
        r2 = u * u + v * v
        k1, k2 = p.lens
        s = 1.0 + k1 * r2 + k2 * r2 * r2
        sx = np.clip(((u * s) * (dh / 2) + dw / 2) / scale, 0, w - 1)
        sy = np.clip(((v * s) * (dh / 2) + dh / 2) / scale, 0, h - 1)
        sampled = img[sy.astype(int), sx.astype(int)]
        x0, y0 = max(ox, idx * half_w), max(oy, 0)
        x1, y1 = min(ox + dw, (idx + 1) * half_w), min(oy + dh, h)
        if x1 > x0 and y1 > y0:
            out[y0:y1, x0:x1] = sampled[y0 - oy:y1 - oy, x0 - ox:x1 - ox]
    return out


# --------------------------------------------------------------------------- golden cases

def make_inputs() -> dict[str, np.ndarray]:
    """Deterministic synthetic test frames (uint8, H x W x 3)."""
    xs, ys = pixel_centres(W, H)
    frames: dict[str, np.ndarray] = {}

    bars = np.zeros((H, W, 3), np.uint8)
    colours = [(255, 255, 255), (255, 255, 0), (0, 255, 255), (0, 255, 0), (255, 0, 255), (255, 0, 0), (0, 0, 255), (0, 0, 0)]
    for i, c in enumerate(colours):
        bars[:, i * W // 8:(i + 1) * W // 8] = c
    frames["colorbars"] = bars

    grad = np.zeros((H, W, 3), np.uint8)
    grad[..., 0] = np.round(xs / W * 255)
    grad[..., 1] = np.round(ys / H * 255)
    grad[..., 2] = np.round((1 - xs / W) * 255)
    frames["gradient"] = grad

    check = (((xs // 20).astype(int) + (ys // 20).astype(int)) % 2) * 255
    frames["checker"] = np.dstack([check, check, check]).astype(np.uint8)

    scene = np.full((H, W, 3), (120, 180, 240), np.uint8)             # sky
    scene[H * 2 // 3:, :] = (60, 160, 70)                              # grass
    sun = (xs - 260) ** 2 + (ys - 40) ** 2 < 25 ** 2
    scene[sun] = (255, 220, 60)
    house = (xs > 60) & (xs < 140) & (ys > 80) & (ys < 140)
    scene[house] = (200, 90, 60)
    roof = (ys > 50) & (ys < 80) & (np.abs(xs - 100) < (ys - 50) * 40 / 30)
    scene[roof] = (120, 40, 30)
    frames["scene"] = scene

    rng = np.random.default_rng(12345)
    frames["noise"] = rng.integers(0, 256, (H, W, 3), dtype=np.uint8)
    return frames


@dataclass
class Case:
    """One golden case: which input, which mask, which render parameters."""
    name: str
    input: str
    mask: MaskParams | None
    params: RenderParams
    prev_mask: MaskParams | None = None
    engines: tuple[str, ...] = ("ios", "android")


def build_cases() -> list[Case]:
    """The 24 golden cases. Feature sizes are chosen for a 320 x 180 frame."""
    blobs = MaskParams("blobs", 40, 6, 0.25, 1001)
    bars = MaskParams("bars", 30, 4, 0.25, 2002)
    patches = MaskParams("patches", 36, 4, 0.25, 3003)
    hard_blobs = MaskParams("blobs", 40, 0, 0.25, 1001)
    none = MaskParams("blobs", 40, 6, 0.0, 7)          # coverage 0 -> empty mask
    blur = Blur((0.5, 0.5), 50, 18, 10)
    ident = [1, 0, 0, 0, 1, 0, 0, 0, 1]
    calib = [0.96, 0.0, 0.0, -0.03, 1.0, 0.0, -0.03, 0.0, 1.0]
    f8 = ("ios", "android", "f8")
    return [
        Case("01_identity_contrast100_nomask", "colorbars", none, RenderParams(fellow_contrast=1.0)),
        Case("02_contrast50_nomask", "colorbars", none, RenderParams(fellow_contrast=0.5)),
        Case("03_contrast20_nomask", "gradient", none, RenderParams(fellow_contrast=0.2)),
        Case("04_contrast10_nomask", "scene", none, RenderParams(fellow_contrast=0.1)),
        Case("05_blobs_contrast20", "scene", blobs, RenderParams(fellow_contrast=0.2)),
        Case("06_blobs_hard_edge", "scene", hard_blobs, RenderParams(fellow_contrast=0.2)),
        Case("07_bars_contrast20", "scene", bars, RenderParams(fellow_contrast=0.2)),
        Case("08_patches_contrast20", "scene", patches, RenderParams(fellow_contrast=0.2)),
        Case("09_blobs_amblyopic_cyan", "scene", blobs, RenderParams(fellow_contrast=0.2, amblyopic_channel="cyan")),
        Case("10_blobs_calibration_matrix", "scene", blobs, RenderParams(fellow_contrast=0.2, calibration=calib)),
        Case("11_blobs_crossfade_half", "scene", bars, RenderParams(fellow_contrast=0.2, cross_fade=0.5), prev_mask=blobs),
        Case("12_blobs_crossfade_zero", "scene", bars, RenderParams(fellow_contrast=0.2, cross_fade=0.0), prev_mask=blobs),
        Case("13_blur_centre", "checker", none, RenderParams(fellow_contrast=0.5, blur=blur)),
        Case("14_blur_offcentre_with_blobs", "scene", blobs, RenderParams(fellow_contrast=0.2, blur=Blur((0.25, 0.7), 40, 12, 8))),
        Case("15_blur_large_sigma", "noise", none, RenderParams(fellow_contrast=0.3, blur=Blur((0.5, 0.5), 80, 30, 20))),
        Case("16_vignette", "gradient", none, RenderParams(fellow_contrast=0.5, vignette=0.6)),
        Case("17_color_matrix_swap_rb", "colorbars", none, RenderParams(fellow_contrast=0.5, color_matrix=[0, 0, 1, 0, 1, 0, 1, 0, 0])),
        Case("18_all_stages", "scene", patches, RenderParams(fellow_contrast=0.15, blur=blur, vignette=0.3, calibration=calib)),
        Case("19_noise_contrast20_blobs", "noise", blobs, RenderParams(fellow_contrast=0.2)),
        Case("20_checker_bars", "checker", bars, RenderParams(fellow_contrast=0.2)),
        Case("21_split_stereo_left", "scene", blobs, RenderParams(fellow_contrast=0.2, encoder="splitStereo", amblyopic_eye="left"), engines=f8),
        Case("22_split_stereo_right_ipd", "scene", blobs, RenderParams(fellow_contrast=0.2, encoder="splitStereo", amblyopic_eye="right", ipd_px=12), engines=f8),
        Case("23_split_stereo_distortion", "checker", none, RenderParams(fellow_contrast=0.5, encoder="splitStereo", lens=(0.15, 0.02)), engines=f8),
        Case("24_bars_contrast100_seed_other", "gradient", MaskParams("bars", 24, 2, 0.4, 4444), RenderParams(fellow_contrast=1.0)),
    ]


# --------------------------------------------------------------------------- generation and checking

def render_case(case: Case, inputs: dict[str, np.ndarray]) -> tuple[np.ndarray, np.ndarray, np.ndarray | None]:
    """Render one case; returns (output8, mask_png8, prev_mask_png8 or None)."""
    src = inputs[case.input]
    mask = generate_mask(case.mask) if case.mask else np.zeros((H, W, 2), np.float32)
    prev = generate_mask(case.prev_mask) if case.prev_mask else None
    out = render(src, mask, case.params, prev)
    return out, mask_to_png_array(mask), (mask_to_png_array(prev) if prev is not None else None)


def case_record(case: Case) -> dict[str, Any]:
    """Manifest entry for a case (JSON-serialisable)."""
    rec = {
        "name": case.name,
        "input": f"inputs/{case.input}.png",
        "mask": asdict(case.mask) if case.mask else None,
        "prevMask": asdict(case.prev_mask) if case.prev_mask else None,
        "params": asdict(case.params),
        "expectedOutput": f"expected/{case.name}_out.png",
        "expectedMask": f"expected/{case.name}_mask.png",
        "expectedPrevMask": f"expected/{case.name}_prevmask.png" if case.prev_mask else None,
        "engines": list(case.engines),
        "toleranceDevice": 2,
        "toleranceEmulator": 4,
    }
    if rec["params"]["blur"] is not None:
        rec["params"]["blur"]["center"] = list(rec["params"]["blur"]["center"])
    rec["params"]["lens"] = list(rec["params"]["lens"])
    return rec


def save_png(path: pathlib.Path, arr: np.ndarray) -> None:
    """Write an RGB uint8 array as PNG."""
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(arr, "RGB").save(path, optimize=True)


def load_png(path: pathlib.Path) -> np.ndarray:
    """Read a PNG as an RGB uint8 array."""
    return np.asarray(Image.open(path).convert("RGB"))


def compare(expected: np.ndarray, actual: np.ndarray, tolerance: int) -> tuple[bool, int, int]:
    """Compare two uint8 images; returns (pass, max_abs_diff, count_over_tolerance)."""
    if expected.shape != actual.shape:
        return False, 255, expected.size
    diff = np.abs(expected.astype(np.int16) - actual.astype(np.int16))
    return bool(diff.max() <= tolerance), int(diff.max()), int(np.count_nonzero(diff > tolerance))


def write_all() -> None:
    """Render and store every input, mask and output, and the manifest."""
    inputs = make_inputs()
    for name, arr in inputs.items():
        save_png(INPUTS / f"{name}.png", arr)
    records = []
    for case in build_cases():
        out, mask8, prev8 = render_case(case, inputs)
        save_png(EXPECTED / f"{case.name}_out.png", out)
        save_png(EXPECTED / f"{case.name}_mask.png", mask8)
        if prev8 is not None:
            save_png(EXPECTED / f"{case.name}_prevmask.png", prev8)
        rec = case_record(case)
        m = generate_mask(case.mask) if case.mask else None
        rec["maskCoverageA"] = round(coverage(m[..., 0]), 4) if m is not None else 0.0
        rec["maskCoverageB"] = round(coverage(m[..., 1]), 4) if m is not None else 0.0
        records.append(rec)
    manifest = {"specVersion": SPEC_VERSION, "frame": {"width": W, "height": H},
                "generatedBy": "Specs/render/render_reference.py", "cases": records}
    MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"wrote {len(records)} cases")


def check_all() -> int:
    """Re-render everything and compare bit-exactly with stored goldens; returns exit code."""
    problems = []
    inputs = make_inputs()
    for name, arr in inputs.items():
        if not np.array_equal(load_png(INPUTS / f"{name}.png"), arr):
            problems.append(f"input {name} differs")
    stored = json.loads(MANIFEST.read_text())
    cases = build_cases()
    if [c.name for c in cases] != [r["name"] for r in stored["cases"]]:
        problems.append("manifest case list differs from build_cases()")
    for case in cases:
        out, mask8, prev8 = render_case(case, inputs)
        ok, mx, _ = compare(load_png(EXPECTED / f"{case.name}_out.png"), out, 0)
        if not ok:
            problems.append(f"{case.name}: output differs (max {mx})")
        if not np.array_equal(load_png(EXPECTED / f"{case.name}_mask.png"), mask8):
            problems.append(f"{case.name}: mask differs")
    for p in problems:
        print("FAIL", p)
    print("OK goldens match the reference" if not problems else f"FAILED {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    if "--write" in sys.argv:
        write_all()
        sys.exit(0)
    sys.exit(check_all())
