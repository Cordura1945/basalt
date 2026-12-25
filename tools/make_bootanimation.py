#!/usr/bin/env python3
"""Draw the boot animation: three basalt columns seen from above and the project name.

Usage: make_bootanimation.py <font.ttf> <bootanimation.zip>

The file in device/basalt/nabu/media was drawn with DejaVuSans.ttf.
"""

import io
import math
import sys
import zipfile

from PIL import Image, ImageDraw, ImageFont

SIZE = 1600
RADIUS = 50
SCALE = 6
# Centers of the hexagons, the same as in the icon of the setup wizard
COLUMNS = ((120, 76), (120 - 26 * math.sqrt(3) - 3, 157), (120 + 26 * math.sqrt(3) + 3, 157))


def frame(font, levels, text_level):
    # Drawn at twice the size for smooth edges
    logo = Image.new("L", (2000, 2000), 0)
    draw = ImageDraw.Draw(logo)
    for (x, y), level in zip(COLUMNS, levels):
        corners = [(1000 + (x - 120 + RADIUS * math.sin(k * math.pi / 3)) * SCALE,
                    1000 + (y - 125 - RADIUS * math.cos(k * math.pi / 3)) * SCALE)
                   for k in range(6)]
        draw.polygon(corners, fill=int(level))
    image = Image.new("L", (SIZE, SIZE), 0)
    image.paste(logo.resize((1000, 1000), Image.LANCZOS), (300, 200))
    ImageDraw.Draw(image).text((SIZE / 2, 1230), "Basalt", font=font, fill=int(text_level), anchor="mm")
    png = io.BytesIO()
    image.convert("RGB").save(png, "PNG")
    return png.getvalue()


def pulse(i):
    return [255 - 75 * (1 - math.cos(2 * math.pi * (i / 60 - k / 3))) for k in range(3)]


def main():
    font = ImageFont.truetype(sys.argv[1], 120)
    # bootanimation needs uncompressed entries
    with zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_STORED) as archive:
        def add(name, data):
            archive.writestr(zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0)), data)

        add("desc.txt", f"{SIZE} {SIZE} 30\nc 1 0 part0 #000000\np 0 0 part1 #000000\n")
        for i in range(30):
            level = (i + 1) / 30
            add(f"part0/{i:05d}.png", frame(font, [v * level for v in pulse(0)], 255 * level))
        for i in range(60):
            add(f"part1/{i:05d}.png", frame(font, pulse(i), 255))


if __name__ == "__main__":
    main()
