#!/usr/bin/env python3
"""Generate Specs/devices/display_profiles.json from devices.csv and therapy_geometry.json.

Every number in display_profiles.json is derived here from the device's physical
dimensions and the therapy constants. Edit the CSV or the geometry file, rerun,
commit both. Never hand-edit the output.

Run:         python3 tools/devices/generate_profiles.py
Check (CI):  python3 tools/devices/generate_profiles.py --check
"""
import csv
import json
import math
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = ROOT / "Specs" / "devices"
CSV = SPEC / "devices.csv"
GEOM = SPEC / "therapy_geometry.json"
OUT = SPEC / "display_profiles.json"

INCH_CM = 2.54
DEG = math.pi / 180.0


def px_per_deg(px_per_cm: float, distance_cm: float) -> float:
    """Pixels subtending one degree of visual angle at the given distance."""
    return px_per_cm * 2.0 * distance_cm * math.tan(0.5 * DEG)


def field_deg(length_cm: float, distance_cm: float) -> float:
    """Visual angle subtended by a length on screen at the given distance."""
    return 2.0 * math.degrees(math.atan(length_cm / (2.0 * distance_cm)))


def r(x, nd=2):
    return round(x, nd)


def build() -> str:
    geom = json.loads(GEOM.read_text())
    mask = geom["mask"]
    blur = geom["fixationBlur"]
    lum = geom["luminance"]
    req = geom["screenRequirements"]
    dist_defaults = geom["viewingDistanceCm"]
    tol = dist_defaults["toleranceFraction"]
    tan_half_deg = math.tan(0.5 * DEG)

    profiles = []
    with CSV.open(newline="") as f:
        for row in csv.DictReader(f):
            diag_in = float(row["diagonalInches"])
            w_px, h_px = int(row["widthPx"]), int(row["heightPx"])
            # Therapy runs in landscape: the long side is horizontal.
            long_px, short_px = max(w_px, h_px), min(w_px, h_px)

            # PPI is derived from geometry; the listed PPI only validates the CSV row.
            ppi = math.hypot(w_px, h_px) / diag_in
            ppi_listed = float(row["ppiListed"]) if row["ppiListed"] else None
            ppi_mismatch = ppi_listed is not None and abs(ppi_listed - ppi) / ppi > 0.03
            px_per_cm = ppi / INCH_CM
            width_cm, height_cm = long_px / px_per_cm, short_px / px_per_cm

            form = row["formFactor"]
            d = float(dist_defaults[form])
            d_tol = [r(d * (1 - tol), 1), r(d * (1 + tol), 1)]

            ppd = px_per_deg(px_per_cm, d)
            hfov = field_deg(width_cm, d)
            vfov = field_deg(height_cm, d)

            mask_px = mask["featureSizeDeg"] * ppd
            soft_px = mask["softEdgeDeg"] * ppd
            blur_r_px = blur["radiusDeg"] * ppd
            blur_sigma_px = blur["sigmaDeg"] * ppd
            feature_area_px = math.pi / 4.0 * mask_px ** 2
            n_features = int(mask["coverageFraction"] * long_px * short_px / feature_area_px) if feature_area_px else 0

            # Distance limits independent of the default distance.
            # Field of view shrinks with distance: min field gives the farthest bound, max field the closest.
            d_farthest_field = width_cm / (2.0 * math.tan(req["minHorizontalFieldDeg"] * DEG / 2.0))
            d_closest_field = width_cm / (2.0 * math.tan(req["maxHorizontalFieldDeg"] * DEG / 2.0))
            # Pixels per degree GROW with distance (one degree covers more screen farther away),
            # so the minimum feature size in pixels is a closest bound and the maximum a farthest bound.
            px_per_cm_deg = px_per_cm * 2.0 * tan_half_deg * mask["featureSizeDeg"]
            d_closest_feature = mask["minFeaturePx"] / px_per_cm_deg
            d_farthest_feature = mask["maxFeaturePx"] / px_per_cm_deg
            d_closest = max(d_closest_field, d_closest_feature)
            d_farthest = min(d_farthest_field, d_farthest_feature)

            max_nits = float(row["maxNits"]) if row["maxNits"] else None
            brightness = None
            if max_nits:
                brightness = {
                    "deviceMaxNits": max_nits,
                    "targetFraction": r(min(1.0, lum["targetNits"] / max_nits), 3),
                    "minFraction": r(min(1.0, lum["minNits"] / max_nits), 3),
                    "maxFraction": r(min(1.0, lum["maxNits"] / max_nits), 3),
                    "note": "assumes a linear brightness-to-nits mapping; F1 refines per device",
                }

            reasons = []
            if diag_in < req["minDiagonalInches"]:
                reasons.append(f"diagonal {diag_in} in below {req['minDiagonalInches']} in floor")
            if hfov < req["minHorizontalFieldDeg"]:
                reasons.append(f"horizontal field {r(hfov, 1)} deg below {req['minHorizontalFieldDeg']} deg at {d} cm")
            if mask_px < mask["minFeaturePx"]:
                reasons.append(f"mask feature {r(mask_px, 1)} px below {mask['minFeaturePx']} px")
            if blur_r_px < blur["minRadiusPx"]:
                reasons.append(f"blur radius {r(blur_r_px, 1)} px below {blur['minRadiusPx']} px")
            if d_closest > d_farthest:
                reasons.append("no viewing distance satisfies all constraints")
            if not (d_closest <= d <= d_farthest):
                reasons.append(f"default distance {d} cm outside allowed range [{r(d_closest, 1)}, {r(d_farthest, 1)}]")

            tier = int(row["tier"])
            profiles.append({
                "id": row["id"],
                "platform": row["platform"],
                "formFactor": form,
                "marketingName": row["marketingName"],
                "tier": tier,
                "therapyAllowed": not reasons,
                "therapyBlockedReasons": reasons,
                "physical": {
                    "diagonalInches": diag_in,
                    "widthCm": r(width_cm),
                    "heightCm": r(height_cm),
                    "landscapePx": [long_px, short_px],
                    "ppi": r(ppi, 1),
                    "ppiListed": ppi_listed,
                    "ppiMismatchOver3pct": ppi_mismatch,
                    "pxPerCm": r(px_per_cm, 2),
                    "refreshHz": int(row["refreshHz"]),
                },
                "viewing": {
                    "defaultDistanceCm": d,
                    "toleranceDistanceCm": d_tol,
                    "allowedDistanceCm": [r(d_closest, 1), r(d_farthest, 1)],
                    "pxPerDegAtDefault": r(ppd, 2),
                    "horizontalFieldDegAtDefault": r(hfov, 1),
                    "verticalFieldDegAtDefault": r(vfov, 1),
                },
                "renderPxAtDefault": {
                    "maskFeaturePx": r(mask_px, 1),
                    "maskSoftEdgePx": r(soft_px, 1),
                    "maskFeatureCountEstimate": n_features,
                    "blurRadiusPx": r(blur_r_px, 1),
                    "blurSigmaPx": r(blur_sigma_px, 1),
                    "targetFps": geom["frameRate"]["tier1TargetFps"] if tier == 1 else geom["frameRate"]["tier2LockedFps"],
                },
                "brightness": brightness,
                "notes": row["notes"],
            })

    out = {
        "$schema": "./display_profiles.schema.json",
        "generatedBy": "tools/devices/generate_profiles.py",
        "geometryVersion": geom["version"],
        "formulas": {
            "ppi": "sqrt(widthPx^2 + heightPx^2) / diagonalInches",
            "pxPerCm": "ppi / 2.54",
            "pxPerDeg": "pxPerCm * 2 * distanceCm * tan(0.5 deg)",
            "fieldDeg": "2 * atan(lengthCm / (2 * distanceCm))",
            "featurePx": "featureDeg * pxPerDeg",
            "allowedDistanceCm": "closest = max(widthCm / (2 tan(maxHorizontalFieldDeg / 2)), minFeaturePx / (pxPerCm * 2 tan(0.5 deg) * featureSizeDeg)); farthest = min(widthCm / (2 tan(minHorizontalFieldDeg / 2)), maxFeaturePx / (pxPerCm * 2 tan(0.5 deg) * featureSizeDeg))",
            "brightnessFraction": "targetNits / deviceMaxNits, clamped to 1",
            "unknownDevice": "compute the same values at runtime from platform-reported pxPerCm and the form-factor default distance; mark confirmedByUser=false and have F1 confirm the physical size before the first session",
        },
        "profiles": profiles,
    }
    return json.dumps(out, indent=2) + "\n"


def main() -> None:
    text = build()
    if "--check" in sys.argv:
        if not OUT.exists() or OUT.read_text() != text:
            print("display_profiles.json is stale; run tools/devices/generate_profiles.py", file=sys.stderr)
            sys.exit(1)
        print("display_profiles.json up to date")
        return
    OUT.write_text(text)
    for p in json.loads(text)["profiles"]:
        flag = "OK" if p["therapyAllowed"] else "NO"
        v, rp = p["viewing"], p["renderPxAtDefault"]
        print(f"{flag} {p['id']:<24} {p['physical']['diagonalInches']:>5} in  ppd {v['pxPerDegAtDefault']:>6}  "
              f"hfov {v['horizontalFieldDegAtDefault']:>5}  mask {rp['maskFeaturePx']:>6} px  "
              f"blur {rp['blurRadiusPx']:>6} px  dist {v['allowedDistanceCm']}")


if __name__ == "__main__":
    main()
