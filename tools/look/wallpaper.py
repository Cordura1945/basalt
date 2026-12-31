#!/usr/bin/env python3
"""Draw the wallpaper of BasaltOS: layers of basalt with turquoise light between them.

Everything is calculated from noise with fixed seeds, no picture is loaded. Needs NumPy, SciPy and
Pillow. Writes the dark and the light picture into device/basalt/look/home/res.

Usage: wallpaper.py
"""
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import map_coordinates

RES = Path(__file__).resolve().parents[2] / "device/basalt/look/home/res"
WIDTH, HEIGHT = 2560, 1600
Y, X = np.mgrid[0:HEIGHT, 0:WIDTH].astype(np.float32)
COLUMN = np.arange(WIDTH)

# Upper edge at the left side, slope, height of the bumps, and the places with light behind the
# edge: centre, width, strength
LAYERS = [
    (-560, .50, 70, [(2150, 420, .9)]),
    (-120, .47, 75, [(1130, 300, 1.0), (1900, 230, .55)]),
    (330, .43, 80, [(2230, 330, 1.1), (1480, 200, .35)]),
    (760, .40, 70, [(1290, 260, .75)]),
    (1130, .36, 62, [(2120, 300, .55), (380, 240, .22)]),
]


def linear(color):
    return np.array([int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]) ** 2.2


def noise(seed, u, v):
    grid = np.random.default_rng(seed).uniform(-1, 1, (256, 256)).astype(np.float32)
    return map_coordinates(grid, [v % 256, u % 256], order=3, mode="grid-wrap", prefilter=False) * 1.6


def rock_height(seed, angle, scale_x, scale_y, octaves=7):
    """Ridged noise. The coarse octaves get round ridges, sharp ones look like a cut."""
    angle = np.radians(angle)
    u = X * np.cos(angle) + Y * np.sin(angle)
    v = -X * np.sin(angle) + Y * np.cos(angle)
    u = u + noise(seed + 77, u / 420, v / 260) * 60  # no straight stripes
    v = v + noise(seed + 78, u / 380, v / 210) * 46
    height, amplitude, weight = 0, 1, 1
    for octave in range(octaves):
        value = noise(seed + octave, u / scale_x * 2 ** octave, v / scale_y * 2 ** octave)
        ridge = (1 - np.sqrt(value ** 2 + .05 / 4 ** octave)) ** 2 * weight
        weight = np.clip(ridge * 1.8, 0, 1)
        height = height + ridge * amplitude
        amplitude *= .5
    return height


def edge_line(seed, scale, octaves=8):
    random = np.random.default_rng(seed)
    line, amplitude = np.zeros(WIDTH), 1
    for octave in range(octaves):
        count = int(WIDTH / scale * 2 ** octave) + 3
        line += amplitude * np.interp(COLUMN / WIDTH * (count - 1), np.arange(count),
                                      random.uniform(-1, 1, count))
        amplitude *= .52
    return line


def draw(light):
    glow_color = linear("#2bc7b8" if light else "#35e6cd")
    stone = linear("#eef3f5" if light else "#48555c")
    image = np.ones((HEIGHT, WIDTH, 3)) * linear("#f3f8f9" if light else "#04090b")
    for i, (start, slope, bumps, lights) in enumerate(LAYERS):
        edge = start + slope * COLUMN + bumps * edge_line(40 + i, 900)
        depth = Y - edge[None]
        inside = np.clip(depth, 0, None)
        height = rock_height(1000 + 50 * i, 24 + 2 * i, 620, 210) * 92
        smooth = np.convolve(np.pad(edge, 60, "edge"), np.ones(121) / 121, "valid")
        height -= 55 * np.exp(-np.clip(Y - smooth[None] + 10, 0, None) / 26)
        dy, dx = np.gradient(height)
        nz = 1 / np.sqrt((dx * 1.25) ** 2 + (dy * 1.25) ** 2 + 1)
        nx, ny = -dx * 1.25 * nz, -dy * 1.25 * nz

        def lit(direction):
            return np.clip((nx * direction[0] + ny * direction[1] + nz * direction[2])
                           / np.linalg.norm(direction), 0, 1)

        key, fill = lit((-.55, -.75, .38)), lit((.7, .1, .6))
        glow = sum(s * np.exp(-((COLUMN - c) / w) ** 2) for c, w, s in lights)[None]
        if light:
            rock = (stone * (.50 + .42 * key + .14 * fill)[..., None]
                    * (1 - .10 * (1 - np.exp(-inside / 500)))[..., None])
        else:
            rock = (stone * (key * (.10 + .42 * np.exp(-inside / 260)) + .055 * fill + .006)[..., None]
                    * (1 - .12 * i))
        # The light falls on the layer behind, whose structure stays visible.
        above = np.clip(-depth, 0, None)
        variation = np.clip(noise(3000 + i, X / 520 + Y / 900, Y / 330) * .35 + 1, .3, 1.8)
        halo = (np.exp(-above / 34) * 1.25 + np.exp(-above / 150) * .55) * glow * variation
        if light:
            alpha = np.clip(halo, 0, 1)[..., None] * .8
            image = (image * (1 - .30 * np.exp(-above / 34)[..., None] * (1 - alpha)) * (1 - alpha)
                     + glow_color * alpha)
        else:
            luminance = image.mean(2, keepdims=True)
            image = (image * (1 - .55 * np.exp(-above / 60)[..., None])
                     + glow_color * halo[..., None] * (.40 + np.clip(luminance * 26, 0, 2.4)))
        rock += glow_color * (np.exp(-inside / 3) * glow * (.1 if light else .4))[..., None]
        mask = np.clip(depth + .5, 0, 1)[..., None]
        image = image * (1 - mask) + rock * mask
    if not light:
        image = image / (1 + .25 * image)
    image += np.random.default_rng(1).normal(0, .0008, image.shape)  # no visible steps in gradients
    file = RES / ("drawable-nodpi" if light else "drawable-night-nodpi") / "wallpaper.jpg"
    Image.fromarray((np.clip(image, 0, 1) ** (1 / 2.2) * 255).astype("uint8")).save(file, quality=92)
    return file


if __name__ == "__main__":
    with ProcessPoolExecutor(2) as pool:
        for path in pool.map(draw, (False, True)):
            print(path)
