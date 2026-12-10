#!/usr/bin/env python3
"""Simplify the illustrated face into flat colour shapes: the small details (stitched patches, forehead wrinkles,
chin dot) are painted over, then every thin line (hair streaks, gaps between teeth, creases) gives way to the area
around it. The eyes are kept as drawn. Writes the face the bundle icon is built from; run make_bundle_icon.py after it.
uv run --with pillow --with numpy --with scipy design/make_simple_icon.py
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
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

# Flat colours, then the most common colour in each neighbourhood wins, so thin lines disappear. Worked on at
# twice the size and scaled back down, for smooth edges.
COLOURS = 22
SMOOTH = 25  # at twice the size: lines up to about 6px wide at the original size go
EYES = [(432, 528, 40, 36), (598, 524, 42, 38)]  # left and right iris with their whites, kept as drawn

face = Image.fromarray(pixels, "RGBA")
big = face.resize((2048, 2048), Image.LANCZOS)
alpha = np.asarray(big.getchannel("A")) > 128
flat = big.convert("RGB").quantize(COLOURS, method=Image.Quantize.MEDIANCUT, kmeans=4)
index = np.asarray(flat).astype(np.uint8) + 1
index[~alpha] = 0
index = np.asarray(Image.fromarray(index).filter(ImageFilter.ModeFilter(SMOOTH))).astype(np.int32)

# Specks that survive take the colour of their surroundings.
for value in np.unique(index):
    regions, count = ndimage.label(index == value)
    sizes = ndimage.sum(np.ones_like(index), regions, range(1, count + 1))
    for label in np.flatnonzero(sizes < 3000) + 1:
        region = regions == label
        ring = ndimage.binary_dilation(region, iterations=2) & ~region
        if ring.any():
            index[region] = np.bincount(index[ring]).argmax()

palette = np.vstack([[0, 0, 0], np.array(flat.getpalette()[: COLOURS * 3]).reshape(-1, 3)])


def nearest(colour):
    return int(np.argmin(np.linalg.norm(palette[1:] - colour, axis=1))) + 1


def widest(values, size):
    """The most common value in each neighbourhood of the given size."""
    return np.asarray(Image.fromarray(values.astype(np.uint8)).resize((1024, 1024), Image.NEAREST)
                      .filter(ImageFilter.ModeFilter(size)).resize((2048, 2048), Image.NEAREST)).astype(np.int32)


# Hair streaks and the gaps between teeth are wider than the smoothing above: where the light hair or the teeth
# fill most of a wider neighbourhood, they take it over.
wide = widest(index, 31)
for light in (nearest((198, 156, 220)), nearest((250, 244, 194))):
    index[(wide == light) & (index > 0)] = light
# Smooth every outline: each colour's area is blurred, and each pixel goes to the colour strongest there.
present = np.unique(index)
weights = np.stack([ndimage.gaussian_filter((index == value).astype(np.float32), 4) for value in present])
index = present[weights.argmax(axis=0)]

out = np.dstack([palette[index], np.where(index > 0, 255, 0)]).astype(np.uint8)
result = Image.fromarray(out, "RGBA").resize(face.size, Image.LANCZOS)

eyes = Image.new("L", face.size, 0)
for x, y, rx, ry in EYES:
    ImageDraw.Draw(eyes).ellipse((x - rx, y - ry, x + rx, y + ry), fill=255)
result.paste(face, (0, 0), eyes.filter(ImageFilter.GaussianBlur(2)))

result.save(VARIANT)
result.save(APP_ICON)
