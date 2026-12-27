#!/usr/bin/env python3
"""Builds Grain's macOS app icon from scripts/assets/grain_icon.jpeg.

The painted artwork already carries its own rounded linen frame that runs to the image edges, with plain beige
background only in the four corner wedges. This script:

1. finds that background (smooth, low-texture pixels flood-filled in from each image corner),
2. crops the smallest square inset at which an n=5 superellipse covers frame only, never background,
3. resizes the crop to the 824x824 macOS icon body and masks it with a 4x-supersampled superellipse,
4. puts it on a transparent 1024x1024 canvas over a soft, low-opacity drop shadow,
5. exports every AppIcon.appiconset size.

Usage: python3 -I scripts/make_app_icon.py   (needs Pillow and NumPy)
"""
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "scripts/assets/grain_icon.jpeg"
ICONSET = ROOT / "Grain/Assets.xcassets/AppIcon.appiconset"

CANVAS = 1024
BODY = 824  # Apple's macOS icon grid: 824 body, 100 px margin each side
EXPONENT = 5.0  # superellipse |x|^n + |y|^n <= 1
SUPERSAMPLE = 4
SAFETY_PX = 3  # extra inset (source pixels) beyond the first clean fit
SHADOW_OFFSET_Y = 10
SHADOW_BLUR = 12
SHADOW_OPACITY = 0.24

SLOTS = {  # file name -> pixel size
    "icon_16x16.png": 16, "icon_16x16@2x.png": 32,
    "icon_32x32.png": 32, "icon_32x32@2x.png": 64,
    "icon_128x128.png": 128, "icon_128x128@2x.png": 256,
    "icon_256x256.png": 256, "icon_256x256@2x.png": 512,
    "icon_512x512.png": 512, "icon_512x512@2x.png": 1024,
}


def box_mean(values: np.ndarray, k: int) -> np.ndarray:
    pad = k // 2
    padded = np.pad(values, ((pad + 1, pad), (pad + 1, pad)), mode="edge")
    c = padded.cumsum(0).cumsum(1)
    return (c[k:, k:] - c[:-k, k:] - c[k:, :-k] + c[:-k, :-k]) / (k * k)


def background_mask(gray: np.ndarray) -> np.ndarray:
    """Plain background: smooth pixels connected to an image corner (the linen frame is textured)."""
    mean = box_mean(gray, 7)
    sd = np.sqrt(np.maximum(box_mean(gray * gray, 7) - mean * mean, 0))
    smooth = sd < 3.2
    h, w = gray.shape
    seen = np.zeros_like(smooth)
    queue = deque((y, x) for y, x in [(0, 0), (0, w - 1), (h - 1, 0), (h - 1, w - 1)] if smooth[y, x])
    for y, x in queue:
        seen[y, x] = True
    while queue:
        y, x = queue.popleft()
        for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
            if 0 <= ny < h and 0 <= nx < w and smooth[ny, nx] and not seen[ny, nx]:
                seen[ny, nx] = True
                queue.append((ny, nx))
    # Grow by 2 px so the anti-aliased edge between background and frame counts as background too.
    grown = Image.fromarray((seen * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))
    return np.asarray(grown) > 0


def superellipse(size: int, supersample: int = 1) -> np.ndarray:
    """Coverage (0..1) of a superellipse filling a size x size square, anti-aliased by supersampling."""
    n = size * supersample
    coords = (np.arange(n) + 0.5) / n * 2 - 1
    inside = (np.abs(coords)[None, :] ** EXPONENT + np.abs(coords)[:, None] ** EXPONENT) <= 1
    if supersample == 1:
        return inside.astype(np.float64)
    return inside.reshape(size, supersample, size, supersample).mean(axis=(1, 3))


def clean_inset(background: np.ndarray) -> int:
    """Smallest square inset at which the superellipse touches no background pixel."""
    size = background.shape[0]
    for inset in range(0, size // 4):
        side = size - 2 * inset
        mask = superellipse(side) > 0
        if not np.any(mask & background[inset:inset + side, inset:inset + side]):
            return inset
    raise SystemExit("No clean inset found")


def main() -> None:
    art = Image.open(SOURCE).convert("RGB")
    if art.width != art.height:
        side = min(art.size)
        art = art.crop(((art.width - side) // 2, (art.height - side) // 2,
                        (art.width + side) // 2, (art.height + side) // 2))
    gray = np.asarray(art.convert("L")).astype(np.float64)
    background = background_mask(gray)
    inset = clean_inset(background) + SAFETY_PX
    side = art.width - 2 * inset
    print(f"source {art.width}px; background pixels {int(background.sum())}; crop inset {inset}px -> {side}px")

    body = art.crop((inset, inset, inset + side, inset + side)).resize((BODY, BODY), Image.LANCZOS)
    alpha = Image.fromarray(np.round(superellipse(BODY, SUPERSAMPLE) * 255).astype(np.uint8))
    body = body.convert("RGBA")
    body.putalpha(alpha)

    origin = (CANVAS - BODY) // 2
    shadow_alpha = Image.new("L", (CANVAS, CANVAS), 0)
    shadow_alpha.paste(alpha, (origin, origin + SHADOW_OFFSET_Y))
    shadow_alpha = shadow_alpha.filter(ImageFilter.GaussianBlur(SHADOW_BLUR))
    shadow_alpha = shadow_alpha.point(lambda v: round(v * SHADOW_OPACITY))
    master = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    master.putalpha(shadow_alpha)
    master.alpha_composite(body, (origin, origin))

    for name, size in SLOTS.items():
        image = master if size == CANVAS else master.resize((size, size), Image.LANCZOS)
        image.save(ICONSET / name, optimize=True)
    print(f"wrote {len(SLOTS)} icons to {ICONSET.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
