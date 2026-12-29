#!/usr/bin/env python3
"""Make the boot animation from its video.

Usage: make_bootanimation.py <video.mp4> <bootanimation.zip>

Needs ffmpeg, numpy, OpenCV and Pillow. The video has 2208x1152 pixels and 363 frames, 60 per second.
It fills the width of the display, every second frame is used.

part0  three dots until sound can be played, see the patch for frameworks/base
part1  the video with its sound as 16 bit PCM
part2  the logo with the three dots until Android has started

The display is much higher than the video. At the start the hexagons are cut off by the upper and the
lower edge of the video, so the rest of them is drawn there.
"""

import io
import math
import subprocess
import sys
import tempfile
import wave
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

WIDTH, HEIGHT, FPS = 1600, 2560, 30  # portrait like the panel
VIDEO_WIDTH, VIDEO_HEIGHT, VIDEO_FRAMES = 2208, 1152, 363
STEP, LOOP = 2, 60
SCALE = WIDTH / VIDEO_WIDTH
# Space above and below the video, in its pixels
MARGIN = 576

# The hexagons, cut out where they are complete: frame, radius with the glow, radius of the corners
CUT_FRAME, CUT_RADIUS, CORNERS = 62, 230, 140.5
# Center and angle there, then the same in the first frames, measured in the video: frame, center, angle
# from CUT_FRAME, size
UPPER = (738.9, 341.8, .058), (
    (5, -244, 404, -3.424, 1.072), (7, -54, 241, -3.021, 1.069), (9, 104, 106, -2.65, 1.066),
    (11, 264, 13, -2.251, 1.063), (13, 414, -51, -1.858, 1.059), (15, 547, -90, -1.513, 1.056),
    (17, 659, -108, -1.239, 1.053), (19, 750, -109, -1.016, 1.05), (21, 825, -96, -0.807, 1.047),
    (23, 884, -80, -0.65, 1.044), (25, 933, -60, -0.536, 1.041), (27, 970, -35, -0.463, 1.038),
    (29, 996, -5, -0.411, 1.034), (31, 1014, 23, -0.356, 1.03), (33, 1023, 53, -0.312, 1.027),
    (35, 1024, 82, -0.271, 1.024), (37, 1019, 110, -0.229, 1.022), (39, 1008, 136, -0.182, 1.019),
    (41, 994, 162, -0.141, 1.017), (43, 976, 185, -0.11, 1.015), (45, 955, 206, -0.083, 1.014),
    (47, 933, 226, -0.06, 1.012),
)
LOWER = (367.3, 697, -.015), (
    (5, 2247, 1143, -3.024, 1.077), (7, 2070, 1195, -2.659, 1.074), (9, 1883, 1226, -2.33, 1.07),
    (11, 1724, 1251, -2.01, 1.067), (13, 1577, 1267, -1.732, 1.063), (15, 1439, 1270, -1.477, 1.059),
    (17, 1311, 1258, -1.225, 1.056), (19, 1190, 1234, -1.001, 1.052), (21, 1071, 1210, -0.794, 1.049),
    (23, 959, 1182, -0.605, 1.045), (25, 860, 1152, -0.464, 1.04), (27, 775, 1118, -0.362, 1.039),
    (29, 703, 1082, -0.285, 1.035), (31, 642, 1046, -0.218, 1.031), (33, 587, 1010, -0.173, 1.027),
    (35, 540, 975, -0.144, 1.023), (37, 499, 942, -0.116, 1.021), (39, 466, 912, -0.09, 1.018),
)
RIGHT = (904.9, 683.5, -.13), (
    (5, 2431, 1165, -4.153, 1.075), (7, 2329, 1095, -3.795, 1.075), (9, 2239, 1036, -3.438, 1.075),
    (11, 2162, 987, -3.077, 1.071), (13, 2097, 947, -2.732, 1.068),
)
DOTS, DOTS_Y, DOTS_COLOR = (774, 800, 826), 1548, (18, 214, 232)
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


def read_video(path, folder):
    """The frames of the video as arrays, and its sound."""
    frames, sound = Path(folder, "video.rgb"), Path(folder, "sound.wav")
    subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-map", "0:v", "-f", "rawvideo", "-pix_fmt", "rgb24", frames,
                    "-map", "0:a", "-ar", "48000", "-c:a", "pcm_s16le", "-fflags", "+bitexact", "-flags:a", "+bitexact",
                    "-map_metadata", "-1", sound], check=True)
    video = np.memmap(frames, np.uint8, "r").reshape(-1, VIDEO_HEIGHT, VIDEO_WIDTH, 3)
    if len(video) != VIDEO_FRAMES:
        sys.exit("This is a different video, the numbers above don't fit.")
    with wave.open(str(sound)) as wav:
        if wav.getnframes() / wav.getframerate() > math.ceil(VIDEO_FRAMES / STEP) / FPS:
            sys.exit("The sound is longer than the video.")
    return video, sound.read_bytes()


class Hexagon:
    """A hexagon of the video. Its glow and edges turn with it, the color gradient inside doesn't."""

    def __init__(self, video, cut, places):
        x, y, angle = cut
        size = CUT_RADIUS * 2 + 1
        image = cv2.getRectSubPix(video[CUT_FRAME - 1].copy(), (size, size), (x, y)).astype(np.float32)
        rows, columns = np.mgrid[-CUT_RADIUS:CUT_RADIUS + 1, -CUT_RADIUS:CUT_RADIUS + 1]
        across = np.abs(columns * math.cos(angle) + rows * math.sin(angle))
        along = np.abs(rows * math.cos(angle) - columns * math.sin(angle))
        # Distance from the edge, negative inside
        edge = np.maximum(across, across / 2 + along * math.sqrt(3) / 2) - CORNERS * math.sqrt(3) / 2
        inside = edge < -9
        points = np.stack([np.ones(inside.sum()), columns[inside], rows[inside]], 1)
        self.gradient = np.linalg.lstsq(points, image[inside], rcond=None)[0]
        self.mask = np.clip(.5 - edge, 0, 1).astype(np.float32)
        self.rest = image - self.fill(columns, rows) * self.mask[..., None]
        self.rest[edge > 62] = 0  # the glow of the others
        self.places = {frame: place for frame, *place in places}

    def fill(self, columns, rows):
        return np.clip(sum(part[..., None] * color for part, color in
                           zip((np.ones(columns.shape), columns, rows), self.gradient)), 0, 255)

    def draw_outside(self, picture, frame):
        """Draws the hexagon, but only above and below the video."""
        if frame not in self.places:
            return
        x, y, angle, size = self.places[frame]
        # Only the surroundings, they are 2 * reach wide
        reach = round(CUT_RADIUS * size)
        cos, sin = math.cos(angle) * size, math.sin(angle) * size
        matrix = np.array([[cos, -sin, reach - (cos - sin) * CUT_RADIUS],
                           [sin, cos, reach - (cos + sin) * CUT_RADIUS]])
        mask, rest = (cv2.warpAffine(part, matrix, (2 * reach, 2 * reach)) for part in (self.mask, self.rest))
        rows, columns = np.mgrid[-reach:reach, -reach:reach]
        drawn = np.clip(self.fill(columns / size, rows / size) * mask[..., None] + rest, 0, 255)
        rows, columns = rows + y + MARGIN, columns + x
        use = ((rows < MARGIN) | (rows >= MARGIN + VIDEO_HEIGHT)) & (columns >= 0) & (columns < VIDEO_WIDTH)
        picture[rows[use], columns[use]] = np.maximum(picture[rows[use], columns[use]], np.round(drawn[use]))


def scaled(picture):
    """The picture in the size of the display, with its first row."""
    height = round(picture.shape[0] * SCALE)
    return cv2.resize(picture, (WIDTH, height), interpolation=cv2.INTER_AREA), (HEIGHT - height) // 2


def draw_dots(display, phase, level):
    rows, columns = np.mgrid[DOTS_Y - 10:DOTS_Y + 10, DOTS[0] - 12:DOTS[-1] + 12]
    part = display[DOTS_Y - 10:DOTS_Y + 10, DOTS[0] - 12:DOTS[-1] + 12]
    for i, center in enumerate(DOTS):
        distance = abs((phase - 20 * i + 30) % 60 - 30)
        light = math.cos(math.pi * distance / 40) ** 2 if distance < 20 else 0
        radius = 4.5 + 1.5 * light
        mask = np.clip(radius - np.hypot(columns + .5 - center, rows + .5 - DOTS_Y) + .5, 0, 1)
        mask = (mask * level * (.34 + .66 * light))[..., None]
        part[:] = np.round(part * (1 - mask) + np.array(DOTS_COLOR) * mask)


def png(display):
    """The visible part as PNG, with its position for trim.txt."""
    display[display.max(axis=2) < 3] = 0
    rows, columns = np.nonzero(display.any(axis=2))
    # A black frame still needs a picture.
    top, bottom, left, right = (rows.min(), max(rows.max(), rows.min() + 1) + 1, columns.min(),
                                max(columns.max(), columns.min() + 1) + 1) if len(rows) else (0, 2, 0, 2)
    data = io.BytesIO()
    Image.fromarray(display[top:bottom, left:right]).save(data, "PNG", optimize=True)
    return data.getvalue(), f"{right - left}x{bottom - top}+{left}+{top}\n"


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    # Uncompressed entries, bootanimation needs them
    with tempfile.TemporaryDirectory() as folder, zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_STORED) as archive:
        video, sound = read_video(sys.argv[1], folder)
        hexagons = [Hexagon(video, *numbers) for numbers in (UPPER, LOWER, RIGHT)]
        numbers = range(1, VIDEO_FRAMES + 1, STEP)

        def black():
            return np.zeros((HEIGHT, WIDTH, 3), np.uint8)

        def show(number):
            picture = np.zeros((VIDEO_HEIGHT + 2 * MARGIN, VIDEO_WIDTH, 3), np.uint8)
            picture[MARGIN:-MARGIN] = video[number - 1]
            for hexagon in hexagons:
                hexagon.draw_outside(picture, number)
            picture, top = scaled(picture)
            display = black()
            display[top:top + len(picture)] = picture
            return display

        def waiting(i):
            display = black()
            draw_dots(display, i, 1)
            return png(display)

        def intro(i):
            display = show(numbers[i])
            # The dots of part0 go out, those of part2 appear.
            level = max(1 - (i + 1) / 8, (i + 1 - len(numbers)) / 16 + 1)
            if level > 0:
                draw_dots(display, 0 if i < 8 else i - len(numbers), level)
            return png(display)

        logo = show(VIDEO_FRAMES)

        def loop(i):
            display = logo.copy()
            draw_dots(display, i, 1)
            return png(display)

        def add(name, data):
            archive.writestr(zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0)), data)

        def add_part(name, draw, count):
            trim = ""
            with ThreadPoolExecutor() as threads:
                for i, (data, position) in enumerate(threads.map(draw, range(count))):
                    add(f"{name}/{i:05d}.png", data)
                    trim += position
            add(f"{name}/trim.txt", trim)

        add("desc.txt", f"{WIDTH} {HEIGHT} {FPS}\n"
            "p 0 0 part0 #000000\nc 1 0 part1 #000000\np 0 0 part2 #000000\n")
        add("shader.txt", SHADER)
        add_part("part0", waiting, LOOP)
        add("part1/audio.wav", sound)
        add_part("part1", intro, len(numbers))
        add_part("part2", loop, LOOP)


if __name__ == "__main__":
    main()
