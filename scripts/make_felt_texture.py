"""Builds the Forest Felt desk mat's textures from Poly Haven's "Curly Teddy Natural" (CC0; Rico Cilliers and
colormass). The cream fleece becomes a deep forest green with softened contrast, and its displacement becomes a
gentle tangent-space normal map. Both are 1024 px, tileable, and written to Grain/Textures/.

Run: python3 scripts/make_felt_texture.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "scripts/textures/curly_teddy_natural_4k.blend/textures"
OUT = ROOT / "Grain/Textures"
SIZE = 1024
# Shadow and highlight of the felt (sRGB): deep forest to a soft moss.
DARK = np.array([0x2C, 0x42, 0x33], np.float32)
LIGHT = np.array([0x5E, 0x7D, 0x64], np.float32)
NORMAL_STRENGTH = 2.2


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    diff = Image.open(SRC / "curly_teddy_natural_diff_4k.jpg").convert("L").resize((SIZE, SIZE), Image.LANCZOS)
    lum = np.asarray(diff, np.float32) / 255
    lo, hi = np.percentile(lum, 2), np.percentile(lum, 98)
    t = np.clip((lum - lo) / (hi - lo), 0, 1)
    t = 0.5 + (t - 0.5) * 0.75  # softer than fleece: pressed felt
    rgb = DARK + (LIGHT - DARK) * t[..., None]
    Image.fromarray(np.clip(rgb + 0.5, 0, 255).astype(np.uint8)).save(OUT / "felt_cloth_diff.jpg", quality=90)

    disp = Image.open(SRC / "curly_teddy_natural_disp_4k.png")
    h = np.asarray(disp.convert("I;16") if disp.mode.startswith("I") else disp.convert("L"), np.float32)
    h = np.asarray(Image.fromarray(h / h.max() * 255).convert("L").resize((SIZE, SIZE), Image.LANCZOS), np.float32) / 255
    # Wrapped central differences keep the map tileable.
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * NORMAL_STRENGTH
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * NORMAL_STRENGTH
    n = np.stack([-dx, dy, np.ones_like(h)], -1)  # OpenGL convention (+Y up), as SceneKit expects
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    Image.fromarray(((n * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8)).save(OUT / "felt_cloth_nor.png")
    print("wrote", OUT / "felt_cloth_diff.jpg", "and", OUT / "felt_cloth_nor.png")


if __name__ == "__main__":
    main()
