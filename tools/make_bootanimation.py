#!/usr/bin/env python3
"""Draw the boot animation from the logo, following the original video.

Usage: make_bootanimation.py <logo.svg> <sound.wav> <bootanimation.zip>

The video has 1280x800 pixels, the display of the tablet has four times as many. So this
draws every frame again from the outlines of the logo. The numbers below were measured in
the video, in its pixels and in frames (30 per second, the first one is 1).

part0  the three dots until sound can be played, see the patch for frameworks/base
part1  the hexagons fall, the name appears (with the sound of the video)
part2  the logo with the three dots until Android has started

The sound is the one of the video, its first 7.5 seconds as 16 bit PCM. It exists only in
the finished file: unzip -p bootanimation.zip part1/audio.wav > sound.wav
"""

import io
import math
import re
import sys
import wave
import xml.etree.ElementTree as ET
import zipfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

# Portrait like the panel. The video is in the middle, only the hexagons start further up.
WIDTH, HEIGHT, FPS = 1600, 2560, 30
VIDEO_CENTER = (640, 400)
SCALE = 2  # display pixels per pixel of the video
SMOOTH = 4  # drawn larger and scaled down
INTRO, LOOP = 240, 60

# From the logo to the video: size, and the position of the left edge and the center line
LOGO_SIZE = 533.5 / 1675
LOGO_LEFT, LOGO_CENTER = 258, 365.5
FINAL_LEFT, FINAL_CENTER = 379, 394.4
# The name is a little smaller: size, moved by
NAME_SIZE, NAME_X, NAME_Y = .31473, 304, 279
# The three hexagons are larger and in the middle before they make room for the name.
LARGE, LARGE_LEFT = 1.414, 587.7

WHITE, CYAN = (241, 245, 247), (2, 180, 195)
# Name: color, center in the logo, first frame at rest, acceleration, brighter by
HEXAGONS = {
    "hex1": ((54, 66, 72), 458, 22, 1.59),
    "hex2": ((15, 98, 112), 367.5, 42.1, 1.485),
    "hex3": (CYAN, 273, 61.9, 1.26),
}
START_Y = -290  # above the display
REBOUND = (0, -1.2, -1.2, -.7, -.2)
FLASH = (30, 19, 10.5, 6, 3, 1.5)
MOVE = (68, 91)
# Where half of the name's brightness is reached
REVEAL = ((98, 400), (102, 460), (106, 487), (110, 513), (118, 568), (126, 631), (134, 699),
          (142, 768), (150, 834), (158, 889), (166, 932), (174, 985))
EDGE = (98, 321, 335)  # more than white, it is multiplied with the transparency
# The reflection that runs over the logo at the end
SHINE = ((186, 280), (190, 350), (192, 385), (194, 426), (196, 468), (204, 661), (212, 853),
         (214, 893), (216, 931), (221, 1010))
SHINE_COLOR = (165, 247, 255)
DOTS, DOTS_Y = (630, 640, 650), 461
# IMAGE_FRAG_BOUNDED_SHADER_SOURCE of bootanimation with highp instead of mediump. That has 11
# bits on this GPU, too few for positions on a display with 2560 rows.
SHADER = """precision highp float;
uniform sampler2D uTexture;
uniform float uFade;
uniform vec4 uImageBoundingBox;
uniform vec2 uDisplaySize;
varying highp vec2 vUv;
void main() {
    vec4 color = vec4(0.0);
    vec2 pixelPos = vUv * uDisplaySize;
    vec2 localUv = (pixelPos - uImageBoundingBox.xy) / uImageBoundingBox.zw;
    if (localUv.x >= 0.0 && localUv.x <= 1.0 && localUv.y >= 0.0 && localUv.y <= 1.0) {
        color = texture2D(uTexture, localUv);
    }
    gl_FragColor = vec4(color.rgb, (1.0 - uFade) * color.a);
}
"""


def table(points, frame):
    return float(np.interp(frame, *zip(*points)))


def smoothstep(value):
    value = np.clip(value, 0, 1)
    return value * value * (3 - 2 * value)


def outlines(path):
    """The points of each closed outline in a path with absolute M, L, C and Z commands."""
    result = []
    for command, numbers in re.findall(r"([MLCZ])([^MLCZ]*)", path):
        points = [tuple(map(float, p.split(","))) for p in numbers.split()]
        if command == "M":
            result.append(points)
        elif command == "L":
            result[-1] += points
        elif command == "C":
            start = np.array(result[-1][-1])
            for i in range(0, len(points), 3):
                a, b, end = map(np.array, points[i:i + 3])
                for t in np.linspace(0, 1, 17)[1:]:
                    result[-1].append(tuple((1 - t) ** 3 * start + 3 * (1 - t) ** 2 * t * a +
                                            3 * (1 - t) * t * t * b + t ** 3 * end))
                start = end
    return result


def area(outline):
    return sum(x0 * y1 - x1 * y0 for (x0, y0), (x1, y1) in zip(outline, outline[1:] + outline[:1]))


class Canvas:
    """A part of the display, given in pixels of the video."""

    def __init__(self, left, top, right, bottom):
        self.x = round((left - VIDEO_CENTER[0]) * SCALE + WIDTH / 2)
        self.y = round((top - VIDEO_CENTER[1]) * SCALE + HEIGHT / 2)
        self.size = (round((right - left) * SCALE), round((bottom - top) * SCALE))
        self.left, self.top = left, top
        self.pixels = np.zeros((self.size[1], self.size[0], 3))
        # Coordinates of the pixels in the video
        self.columns = left + (np.arange(self.size[0]) + .5) / SCALE
        self.rows = top + (np.arange(self.size[1])[:, None] + .5) / SCALE

    def mask(self, shapes, scale, dx, dy):
        """How much of each pixel the shapes cover, from 0 to 1."""
        image = Image.new("L", (self.size[0] * SMOOTH, self.size[1] * SMOOTH), 0)
        draw = ImageDraw.Draw(image)
        for shape in shapes:
            outer = max(shape, key=lambda o: abs(area(o)))
            for outline in sorted(shape, key=lambda o: -abs(area(o))):
                hole = area(outline) * area(outer) < 0
                draw.polygon([((x * scale + dx - self.left) * SCALE * SMOOTH,
                               (y * scale + dy - self.top) * SCALE * SMOOTH)
                              for x, y in outline], fill=0 if hole else 255)
        return np.asarray(image.resize(self.size, Image.BOX)) / 255

    def paint(self, mask, color):
        mask = mask[..., None]
        self.pixels = self.pixels * (1 - mask) + np.asarray(color, float) * mask

    def png(self):
        """The visible part as PNG, with its position for trim.txt."""
        pixels = np.clip(self.pixels + .5, 0, 255).astype(np.uint8)
        pixels[pixels.max(axis=2) < 3] = 0
        rows, columns = np.nonzero(pixels.any(axis=2))
        # A black frame still needs a picture.
        top, bottom, left, right = (rows.min(), rows.max() + 1, columns.min(),
                                    columns.max() + 1) if len(rows) else (0, 2, 0, 2)
        # Parts above the display can't be drawn.
        top = max(top, -self.y)
        bottom = max(bottom, top + 2)
        data = io.BytesIO()
        Image.fromarray(pixels[top:bottom, left:right]).save(data, "PNG", optimize=True)
        return data.getvalue(), \
            f"{right - left}x{bottom - top}+{self.x + left}+{self.y + top}\n"


def draw_dots(canvas, phase, level):
    for i, center in enumerate(DOTS):
        distance = abs((phase - 20 * i + 30) % 60 - 30)
        light = math.cos(math.pi * distance / 40) ** 2 if distance < 20 else 0
        radius = 1.9 + .65 * light
        away = np.hypot(canvas.columns - center, canvas.rows - DOTS_Y)
        mask = np.clip((radius - away) * SCALE + .5, 0, 1)
        canvas.paint(mask * level * (.34 + .66 * light), CYAN)


def draw_falling(canvas, logo, frame):
    size = LOGO_SIZE * LARGE
    for name, (color, center, landing, gravity) in HEXAGONS.items():
        rest = FINAL_CENTER + (center - LOGO_CENTER) * size
        start = landing - math.sqrt((rest - START_Y) / gravity)
        if frame < start:
            continue
        after = round(frame - landing + .4)
        if after < 0:
            y, flash = START_Y + gravity * (frame - start) ** 2, 0
        else:
            y = rest + (REBOUND[after] if after < len(REBOUND) else 0)
            flash = FLASH[after] if after < len(FLASH) else 0
        mask = canvas.mask(logo[name], size, LARGE_LEFT - LOGO_LEFT * size, y - center * size)
        canvas.paint(mask, np.array(color) + flash)


def draw_logo(canvas, logo, frame):
    """The hexagons on their way to the left, then the name and the reflection."""
    moved = smoothstep((frame - MOVE[0]) / (MOVE[1] - MOVE[0]))
    size = LOGO_SIZE * (LARGE + (1 - LARGE) * moved)
    left = LARGE_LEFT + (FINAL_LEFT - LARGE_LEFT) * moved
    place = size, left - LOGO_LEFT * size, FINAL_CENTER - LOGO_CENTER * size
    for name, (color, *_) in HEXAGONS.items():
        canvas.paint(canvas.mask(logo[name], *place), color)
    if frame < REVEAL[0][0]:
        return
    edge = table(REVEAL, frame) if frame <= REVEAL[-1][0] else 2000
    visible = 1 - smoothstep((canvas.columns - edge + 48.8) / 80.4)
    front = np.clip((canvas.columns - edge + 34.8) / 35.9, 0, 1)[None, :, None]
    name_place = NAME_SIZE, NAME_X, NAME_Y
    text, system = (canvas.mask(logo[name], *name_place) for name in ("text", "os"))
    for mask, color in ((text, WHITE), (system, CYAN)):
        canvas.paint(mask * visible,
                     np.array(color) * (1 - front) + np.array(EDGE) * front)
    if SHINE[0][0] <= frame <= SHINE[-1][0]:
        away = canvas.columns - table(SHINE, frame) + .43 * (canvas.rows - FINAL_CENTER)
        shapes = text + system + canvas.mask([s for name in HEXAGONS for s in logo[name]], *place)
        shapes = np.minimum(shapes, 1)
        glow = Image.fromarray((shapes * 255).astype(np.uint8)).filter(
            ImageFilter.GaussianBlur(4 * SCALE))
        band = np.exp(-(away / 21) ** 2)
        canvas.pixels += ((1 - shapes) * (np.asarray(glow) / 255) ** 1.5 * band)[..., None] * \
            np.array((0, 60, 72))
        canvas.paint(shapes * band * .87, SHINE_COLOR)


def intro(logo, frame):
    if frame <= MOVE[0]:
        canvas = Canvas(580, -330, 710, 480)
        draw_falling(canvas, logo, frame)
    else:
        canvas = Canvas(360, 310, 930, 480)
        draw_logo(canvas, logo, frame)
    if frame <= 8:
        # The dots of part0 go out.
        draw_dots(canvas, 0, 1 - frame / 8)
    elif frame > 224:
        draw_dots(canvas, frame, (frame - 224) / 16)
    return canvas


def loop(logo, i):
    canvas = Canvas(360, 310, 930, 480)
    draw_logo(canvas, logo, INTRO + 1)
    draw_dots(canvas, i, 1)
    return canvas


def waiting(i):
    canvas = Canvas(620, 450, 660, 470)
    draw_dots(canvas, i, 1)
    return canvas


def main():
    logo = {}
    for path in ET.parse(sys.argv[1]).iter("{http://www.w3.org/2000/svg}path"):
        logo.setdefault(path.get("id").split("-")[0], []).append(outlines(path.get("d")))
    with wave.open(sys.argv[2]) as sound:
        if sound.getsampwidth() != 2 or sound.getnframes() / sound.getframerate() > INTRO / FPS:
            sys.exit("The sound needs 16 bits and must not be longer than the intro.")

    # bootanimation needs uncompressed entries
    with zipfile.ZipFile(sys.argv[3], "w", zipfile.ZIP_STORED) as archive:
        def add(name, data):
            archive.writestr(zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0)), data)

        def add_part(name, frames):
            trim = ""
            for i, canvas in enumerate(frames):
                png, position = canvas.png()
                add(f"{name}/{i:05d}.png", png)
                trim += position
            add(f"{name}/trim.txt", trim)

        add("desc.txt", f"{WIDTH} {HEIGHT} {FPS}\n"
            "p 0 0 part0 #000000\nc 1 0 part1 #000000\np 0 0 part2 #000000\n")
        add("shader.txt", SHADER)
        add_part("part0", (waiting(i) for i in range(LOOP)))
        with open(sys.argv[2], "rb") as sound:
            add("part1/audio.wav", sound.read())
        add_part("part1", (intro(logo, frame) for frame in range(1, INTRO + 1)))
        add_part("part2", (loop(logo, i) for i in range(LOOP)))


if __name__ == "__main__":
    main()
