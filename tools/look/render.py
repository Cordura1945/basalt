#!/usr/bin/env python3
"""Draw the icons from tools/look/icons/*.svg into device/basalt/look/icons.

Needs Chrome or Chromium and Pillow. The files without a suffix for the density of a screen are
432 pixels wide, the size of an adaptive icon (108 dp) on the densest screens.

Usage: render.py [name...]
"""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[2]
CHROME = os.environ.get("CHROME", "google-chrome")


def render(svg, png):
    with tempfile.TemporaryDirectory() as profile:
        subprocess.run([CHROME, "--headless=new", "--no-sandbox", "--hide-scrollbars",
                        "--default-background-color=00000000", f"--user-data-dir={profile}",
                        "--window-size=432,432", f"--screenshot={png}", svg.as_uri()],
                       check=True, stderr=subprocess.DEVNULL, stdout=subprocess.DEVNULL, timeout=60)


def main():
    names = sys.argv[1:]
    for svg in sorted((ROOT / "tools/look/icons").glob("*.svg")):
        app, layer = svg.stem.split("-")
        if names and app not in names:
            continue
        png = ROOT / "device/basalt/look/icons" / app / "res/mipmap-xxxhdpi" / f"{layer}.png"
        png.parent.mkdir(parents=True, exist_ok=True)
        render(svg, png)
        image = Image.open(png)
        assert image.size == (432, 432), svg
        if layer == "monochrome":  # black on white becomes a mask
            mask = ImageOps.invert(image.convert("L"))
            image = Image.new("LA", image.size, 255)
            image.putalpha(mask)
        image.save(png, optimize=True)
        print(png.relative_to(ROOT))


if __name__ == "__main__":
    main()
