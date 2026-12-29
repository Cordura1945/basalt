#!/usr/bin/env python3
"""Draw the characters of the boot menu into font.h (DejaVu Sans, free license).

Only needed after a change of the texts. Usage: make_font.py <DejaVuSans.ttf> > font.h
"""
import sys

from PIL import Image, ImageDraw, ImageFont

TEXTS = "Startauswahl Basalt Windows 11 Basalt startet in 0123456789 s Lautstärketasten: auswählen Ein/Aus-Taste: starten"
SIZE = 48

font = ImageFont.truetype(sys.argv[1], SIZE)
ascent, descent = font.getmetrics()
height = (ascent + descent + 1) // 2 * 2
glyphs, runs = [], []
for char in sorted(set(TEXTS)):
    width = (round(font.getlength(char)) + 1) // 2 * 2
    image = Image.new("L", (width, height))
    ImageDraw.Draw(image).text((0, 0), char, font=font, fill=255)
    glyphs.append((ord(char), width, len(runs)))
    pixels = [value * 15 // 255 for value in image.tobytes()]
    i = 0
    while i < len(pixels):
        n = 1
        while n < 16 and i + n < len(pixels) and pixels[i + n] == pixels[i]:
            n += 1
        runs.append(pixels[i] << 4 | n - 1)
        i += n

print("/* Created by make_font.py from DejaVu Sans. Runs: 4 bits opacity, 4 bits length - 1 */")
print("#pragma once\n\n#include <stdint.h>\n")
print(f"#define FONT_HEIGHT {height}")
print(f"#define FONT_MAX_WIDTH {max(g[1] for g in glyphs)}\n")
print("struct glyph {\n    char c;\n    uint8_t width;\n    uint32_t offset;\n};\n")
print("static const struct glyph glyphs[] = {")
for code, width, offset in glyphs:
    print(f"    {{ (char){code}, {width}, {offset} }},")
print("};\n\nstatic const uint8_t font_runs[] = {")
for i in range(0, len(runs), 24):
    print("    " + ",".join(map(str, runs[i:i + 24])) + ",")
print("};")
