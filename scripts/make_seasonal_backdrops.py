#!/usr/bin/env python3
"""Softly blurred seasonal window backdrops, matching winter_backdrop_soft.jpg.

build_room.py makes the winter backdrop inside Blender: the 2048 px photo blurred with a separable Gaussian
(sigma 3.0 px, kernel radius 9, reflected edges) applied straight to the stored sRGB values, saved as JPEG at
quality 92. This script applies exactly the same blur outside Blender to the spring, summer and fall photos and
writes <season>_backdrop_soft.jpg next to the winter one in scripts/textures/.

Usage: python3 -I scripts/make_seasonal_backdrops.py   (needs Pillow and NumPy)
"""
from pathlib import Path

import numpy as np
from PIL import Image

TEXTURES = Path(__file__).resolve().parent / "textures"
REFERENCE = TEXTURES / "winter_backdrop_soft.jpg"
SOURCES = {"spring": "spring.jpeg", "summer": "summer.jpeg", "fall": "fall.jpeg"}
BLUR_SIGMA = 3.0  # same as BACKDROP_BLUR_SIGMA in build_room.py (pixels at 2048 px)
JPEG_QUALITY = 92  # same as build_room.write_image


def gaussian_blur(rgb: np.ndarray, sigma: float) -> np.ndarray:
    """Separable Gaussian blur with reflected edges; rgb is (h, w, c). Same as build_room.gaussian_blur."""
    radius = max(1, int(round(sigma * 3)))
    x = np.arange(-radius, radius + 1)
    kernel = np.exp(-(x ** 2) / (2 * sigma ** 2))
    kernel /= kernel.sum()
    for axis in (0, 1):
        pad = [(0, 0)] * rgb.ndim
        pad[axis] = (radius, radius)
        padded = np.pad(rgb, pad, mode="reflect")
        out = np.zeros_like(rgb)
        n = rgb.shape[axis]
        for offset, weight in zip(range(2 * radius + 1), kernel):
            out += weight * np.take(padded, range(offset, offset + n), axis=axis)
        rgb = out
    return rgb


def fit_square(image: Image.Image, size: tuple[int, int]) -> Image.Image:
    """Center-crops to the reference's aspect ratio, then resizes to its exact pixel size (no-op if equal)."""
    target_w, target_h = size
    scale = max(target_w / image.width, target_h / image.height)
    crop_w, crop_h = round(target_w / scale), round(target_h / scale)
    left, top = (image.width - crop_w) // 2, (image.height - crop_h) // 2
    image = image.crop((left, top, left + crop_w, top + crop_h))
    return image if image.size == size else image.resize(size, Image.LANCZOS)


def main() -> None:
    size = Image.open(REFERENCE).size
    for season, name in SOURCES.items():
        photo = fit_square(Image.open(TEXTURES / name).convert("RGB"), size)
        rgb = np.asarray(photo).astype(np.float32) / 255
        soft = np.clip(gaussian_blur(rgb, BLUR_SIGMA) * 255 + 0.5, 0, 255).astype(np.uint8)
        target = TEXTURES / f"{season}_backdrop_soft.jpg"
        Image.fromarray(soft).save(target, quality=JPEG_QUALITY, dpi=(72, 72))
        print(f"wrote {target.name}: {size[0]}x{size[1]}, Gaussian sigma {BLUR_SIGMA} px, JPEG q{JPEG_QUALITY}")


if __name__ == "__main__":
    main()
