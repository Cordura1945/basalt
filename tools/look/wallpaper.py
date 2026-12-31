#!/usr/bin/env python3
"""Draw the wallpaper of BasaltOS: a calm gradient for the dark and one for the light theme.

The colours below are interpolated, no picture is loaded. Fine noise keeps the 8 bits per colour from
showing as bands. Needs NumPy, SciPy and Pillow. Writes both pictures into
device/basalt/look/home/res.

Usage: wallpaper.py
"""
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.interpolate import RectBivariateSpline
from scipy.ndimage import gaussian_filter

RES = Path(__file__).resolve().parents[2] / "device/basalt/look/home/res"
WIDTH, HEIGHT = 2560, 1600
# The gradient is so smooth that a small picture is enough for the calculation.
SCALE = 8

# Places of the colours, as part of the width and of the height
X = (0, .06, .20, .36, .50, .64, .82, 1)
Y = (0, .25, .42, .56, .70, .83, 1)
# Graphite with a soft grey light at the left and a turquoise one at the right
DARK = """
    181b20 1c1f24 22252a 1d2228 172025 152427 102a2b 0a1d21
    1c1f24 212429 2a2e34 23282e 1c272b 192d31 133234 0c2627
    191c21 1d2025 22282e 20252b 1c272b 182d30 143335 0d2728
    16191e 181b20 1b2026 1a1f25 172226 14272b 102c2f 0b2224
    11151a 13161d 151a1e 131a20 131c21 122124 0f2427 091c20
    0e1317 0f1419 13181e 10171d 0f181d 0e1c1f 0b1d21 09181d
    0c1117 0d1216 10151b 0b1519 0a1418 0b161a 081a1e 06151a
"""
# From nearly white to a light turquoise
LIGHT = """
    f3f3f3 f3f3f3 f1f1f1 eaedee e5e9ea dde5e7 d0e0e0 c5d9d8
    f3f3f3 f1f1f1 eeefef e7ebee e1e7e9 d8e3e3 cbdedd bfd9d8
    eff1f0 eeeff1 e5e9ea e3e9e9 dbe5e6 d3e1e1 c7dbda b9d7d7
    ecedef eaedee e5eaec dee7e6 d7e2e3 cedede c1d9d9 b6d6d5
    e7ebec e6eaeb e0e8e9 d9e3e4 d1dfe0 c9dbdb bed8d7 b1d4d3
    e4eaea e2e8ea dee7e7 d5e1e1 cddddd c6dbdc b9d7d6 add4d3
    dfe7e7 dee7e8 d9e4e5 d1dfe0 c9dbdc c1d9d9 b6d6d5 acd4d3
"""


def gradient(colors):
    points = np.array([[int(color[i:i + 2], 16) for i in (0, 2, 4)] for color in colors.split()],
                      np.float64).reshape(len(Y), len(X), 3)
    width, height = WIDTH // SCALE, HEIGHT // SCALE
    small = np.stack([gaussian_filter(
        RectBivariateSpline(Y, X, points[..., i], kx=1, ky=1)(
            np.linspace(0, 1, height), np.linspace(0, 1, width)), height / 14, mode="nearest")
        for i in range(3)], -1)
    return np.stack([RectBivariateSpline(np.linspace(0, 1, height), np.linspace(0, 1, width),
                                         small[..., i])(
        np.linspace(0, 1, HEIGHT), np.linspace(0, 1, WIDTH)) for i in range(3)], -1)


def main():
    noise = np.random.default_rng(1).normal(0, 1, (HEIGHT, WIDTH, 3))
    for directory, colors in (("drawable-nodpi", LIGHT), ("drawable-night-nodpi", DARK)):
        picture = np.clip(np.rint(gradient(colors) + noise), 0, 255).astype(np.uint8)
        Image.fromarray(picture).save(RES / directory / "wallpaper.jpg", quality=95, subsampling=0,
                                      optimize=True)


if __name__ == "__main__":
    main()
