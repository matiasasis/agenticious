#!/usr/bin/env python3
"""Simplify the illustrated face: the same shapes and colours, without the small details (the stitched patches,
forehead wrinkles, chin dot and hair streaks), so it reads at Dock and ⌘Tab sizes. Writes the face the bundle
icon is built from; run make_bundle_icon.py after it.
uv run --with pillow --with numpy --with scipy design/make_simple_icon.py
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

DESIGN = Path(__file__).parent
SOURCE = DESIGN / "icon-variants" / "8-face-transparent.png"
VARIANT = DESIGN / "icon-variants" / "9-face-simple.png"
APP_ICON = DESIGN.parent / "Sources/Agenticious/Resources/AppIcon.png"

# Details painted over with the colour around them, in the source's 1024px coordinates.
ELLIPSES = [
    (407, 380, 42, 40),  # patch on the forehead
    (758, 240, 44, 40),  # patch on the hat
    (515, 785, 14, 14),  # chin dot
]
WRINKLES = [(440, 395), (600, 392), (625, 420), (595, 458), (520, 472), (440, 456), (425, 420)]

face = Image.open(SOURCE).convert("RGBA")
pixels = np.asarray(face).copy()
opaque = pixels[..., 3] > 200


def fill(mask_image):
    """Paints the masked area in the most common colour just outside it."""
    mask = np.asarray(mask_image) > 0
    ring = ndimage.binary_dilation(mask, iterations=10) & ~mask & opaque
    colours, counts = np.unique(pixels[ring][:, :3] // 8, axis=0, return_counts=True)
    common = colours[counts.argmax()]
    near = ring & np.all(pixels[..., :3] // 8 == common, axis=-1)
    pixels[mask, :3] = np.median(pixels[near][:, :3], axis=0)


for x, y, rx, ry in ELLIPSES:
    mask = Image.new("L", face.size, 0)
    ImageDraw.Draw(mask).ellipse((x - rx, y - ry, x + rx, y + ry), fill=255)
    fill(mask)

mask = Image.new("L", face.size, 0)
ImageDraw.Draw(mask).polygon(WRINKLES, fill=255)
fill(mask)

# Hair: the thin darker streaks inside the light purple give way to it. Only light-purple neighbourhoods are touched,
# so the hair's outline and the darker purple underneath stay as drawn.
rgb = pixels[..., :3].astype(int)
hair_light = (rgb[..., 0] > 160) & (rgb[..., 2] > 190) & (rgb[..., 1] < 175) & opaque
around = ndimage.uniform_filter(hair_light.astype(float), 25) > 0.6
streak = around & ~hair_light & opaque & (rgb[..., 0] > 90) & (rgb[..., 2] > 120) & (rgb[..., 1] < 140)
streak = ndimage.binary_dilation(streak, iterations=2) & around
if streak.any():
    light = np.median(pixels[hair_light][:, :3], axis=0)
    pixels[streak, :3] = light

result = Image.fromarray(pixels, "RGBA")
result.save(VARIANT)
result.save(APP_ICON)
