#!/usr/bin/env python3
"""Draw the mascot as a low-poly face: flat facets, few details, readable at Dock and ⌘Tab sizes.
Writes the transparent face the bundle icon is built from; run make_bundle_icon.py after it.
uv run --with pillow design/make_poly_icon.py
"""
from pathlib import Path

from PIL import Image, ImageDraw

DESIGN = Path(__file__).parent
VARIANT = DESIGN / "icon-variants" / "9-low-poly.png"
APP_ICON = DESIGN.parent / "Sources/Agenticious/Resources/AppIcon.png"

CANVAS = 1024
SS = 4  # drawn this many times larger, then scaled down for smooth edges

HAIR_LIGHT = (190, 130, 230)
HAIR = (154, 92, 204)
HAIR_DARK = (110, 58, 160)
SKIN_LIGHT = (222, 238, 214)
SKIN = (196, 222, 188)
SKIN_DARK = (160, 196, 152)
SOCKET = (112, 62, 150)
INK = (22, 16, 30)
WHITE = (246, 246, 240)
GREEN_EYE = (60, 170, 80)
YELLOW_EYE = (236, 196, 40)
LIME = (166, 240, 60)
HAT = (30, 26, 36)
HAT_TOP = (56, 50, 64)
TEETH = (250, 238, 196)
COLLAR = (226, 206, 240)
TIE = (96, 44, 132)

image = Image.new("RGBA", (CANVAS * SS, CANVAS * SS), (0, 0, 0, 0))
draw = ImageDraw.Draw(image)


def poly(color, *points):
    draw.polygon([(x * SS, y * SS) for x, y in points], fill=color + (255,))


# Collar and tie, under the chin.
poly(COLLAR, (410, 750), (512, 820), (470, 890), (384, 820))
poly(COLLAR, (614, 750), (512, 820), (554, 890), (640, 820))
poly(TIE, (512, 820), (548, 862), (530, 950), (494, 950), (476, 862))

# Hair: a spiky crown behind the head, lit from the upper left.
poly(HAIR_DARK, (262, 600), (176, 520), (286, 500), (200, 400), (330, 410), (290, 290), (410, 350),
     (430, 220), (520, 320), (610, 230), (640, 350), (760, 300), (730, 420), (850, 420), (770, 520),
     (860, 600), (750, 630), (800, 720), (660, 680), (512, 640), (364, 680), (224, 720), (276, 630))
poly(HAIR, (262, 600), (176, 520), (286, 500), (200, 400), (330, 410), (290, 290), (410, 350),
     (430, 220), (520, 320), (512, 480), (360, 560))
poly(HAIR_LIGHT, (290, 290), (410, 350), (430, 220), (476, 380), (370, 440))

# Head: a wide faceted shield, light on the left, shaded on the right.
poly(SKIN, (512, 360), (668, 400), (704, 530), (668, 670), (574, 770), (450, 770), (356, 670), (320, 530), (356, 400))
poly(SKIN_LIGHT, (512, 360), (356, 400), (320, 530), (432, 486))
poly(SKIN_DARK, (512, 360), (668, 400), (704, 530), (668, 670), (612, 600), (598, 480))
poly(SKIN_DARK, (450, 770), (574, 770), (512, 730))

# Eyes: violet sockets, a green and a yellow iris, angry brows.
poly(SOCKET, (370, 520), (424, 488), (490, 508), (500, 558), (446, 588), (380, 570))
poly(SOCKET, (534, 508), (600, 488), (654, 520), (644, 570), (578, 588), (524, 558))
poly(WHITE, (390, 530), (434, 508), (480, 524), (484, 554), (442, 574), (398, 560))
poly(WHITE, (544, 524), (590, 508), (634, 530), (626, 560), (582, 574), (540, 554))
poly(GREEN_EYE, (418, 522), (452, 516), (466, 542), (452, 566), (422, 566), (410, 542))
poly(YELLOW_EYE, (556, 518), (592, 514), (606, 540), (594, 566), (562, 568), (550, 542))
poly(INK, (430, 532), (448, 532), (452, 546), (440, 556), (426, 546))
poly(INK, (568, 530), (588, 530), (592, 544), (580, 556), (564, 546))
poly(INK, (356, 486), (496, 494), (506, 516), (430, 492), (366, 506))
poly(INK, (668, 486), (528, 494), (518, 516), (594, 492), (658, 506))

# Nose: one shaded facet.
poly(SKIN_DARK, (512, 560), (542, 626), (512, 638), (484, 626))

# The grin: corners curled up, a single band of teeth.
poly(INK, (372, 642), (430, 668), (512, 676), (594, 668), (652, 642), (620, 712), (512, 744), (404, 712))
poly(TEETH, (398, 656), (430, 672), (512, 682), (594, 672), (626, 656), (608, 688), (512, 704), (416, 688))
for x in (446, 478, 512, 546, 578):
    draw.line([(x * SS, 676 * SS), (x * SS, 702 * SS)], fill=INK + (255,), width=5 * SS)


def tilted(points, angle=16, pivot=(630, 392)):
    from math import cos, radians, sin
    a = radians(angle)
    px, py = pivot
    return [(px + (x - px) * cos(a) - (y - py) * sin(a), py + (x - px) * sin(a) + (y - py) * cos(a)) for x, y in points]


# Top hat, cocked to the right: drawn upright on its brim, then tilted as one piece.
poly(HAT, *tilted([(500, 380), (780, 380), (800, 404), (480, 404)]))
poly(HAT, *tilted([(560, 384), (548, 180), (732, 180), (720, 384)]))
poly(HAT_TOP, *tilted([(548, 180), (732, 180), (720, 214), (560, 214)]))
poly(LIME, *tilted([(556, 300), (724, 300), (721, 352), (559, 352)]))
poly(HAT_TOP, *tilted([(500, 380), (780, 380), (770, 390), (510, 390)]))

image = image.resize((CANVAS, CANVAS), Image.LANCZOS)
image.save(VARIANT)
image.save(APP_ICON)
