#!/usr/bin/env python3
"""Checks that the parts of device/basalt/look fit together. Android reports none of this: it
leaves out a missing overlay, an unknown app or an icon that lies on another one."""
import re
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOOK = ROOT / "device/basalt/look"
LAUNCHER = "{http://schemas.android.com/apk/res-auto/com.android.launcher3}"
ANDROID = "{http://schemas.android.com/apk/res/android}"
COLUMNS, ROWS = 6, 5


class Look(unittest.TestCase):
    def test_modules(self):
        """look.mk installs exactly the modules that exist."""
        installed = re.findall(r"^    (\S+)", (LOOK / "look.mk").read_text(), re.MULTILINE)
        defined = [name for file in LOOK.glob("*/Android.bp")
                   for name in re.findall(r'^    name: "([^"]+)"', file.read_text(), re.MULTILINE)
                   if not name.endswith("_license")]
        self.assertEqual(sorted(installed), sorted(defined))
        self.assertEqual(len(defined), len(set(defined)))

    def test_copied_into_the_tree(self):
        """nabu.mk includes the directory, so sync.sh has to copy it."""
        self.assertIn("device/basalt/look/look.mk", (ROOT / "device/basalt/nabu/nabu.mk").read_text())
        self.assertRegex((ROOT / "scripts/sync.sh").read_text(), r"for dir in [^;]*\blook\b[^;]*;")

    def test_home_screen(self):
        """Everything lies inside the grid and nothing covers another item."""
        dock, home = [], {}
        for item in ET.parse(LOOK / "home/res/xml/partner_default_layout.xml").getroot():
            name = item.get(LAUNCHER + "className")
            screen, x, y, width, height = (
                int(item.get(LAUNCHER + key, "1"))
                for key in ("screen", "x", "y", "spanX", "spanY"))
            if item.get(LAUNCHER + "container") == "-101":
                self.assertEqual(screen, x, name)
                dock.append(screen)
                continue
            self.assertLessEqual(x + width, COLUMNS, name)
            self.assertLessEqual(y + height, ROWS, name)
            for cell in [(screen, i, j) for i in range(x, x + width) for j in range(y, y + height)]:
                self.assertNotIn(cell, home, name)
                home[cell] = name
        self.assertEqual(dock, list(range(COLUMNS)))

    def test_own_classes(self):
        """The classes in the manifest and on the home screen exist."""
        names = {element.get(ANDROID + "name")
                 for element in ET.parse(LOOK / "home/AndroidManifest.xml").iter()
                 if element.tag in ("activity", "receiver", "service")}
        names = {name.replace("basalt.home", "", 1).lstrip(".") for name in names}
        sources = {file.stem for file in (LOOK / "home/src/basalt/home").glob("*.java")}
        self.assertEqual(names, sources)
        for item in ET.parse(LOOK / "home/res/xml/partner_default_layout.xml").getroot():
            if item.get(LAUNCHER + "packageName") == "basalt.home":
                self.assertIn(item.get(LAUNCHER + "className").rpartition(".")[2], sources)

    def test_icons(self):
        """Every icon has a source, all three layers, and every layer a file."""
        overlays = sorted(file.parent.name for file in LOOK.glob("icons/*/AndroidManifest.xml"))
        self.assertGreater(len(overlays), 0)
        for name in overlays:
            res = LOOK / "icons" / name / "res"
            files = {f"{file.parent.name.partition('-')[0]}/{file.stem}" for file in res.glob("*/*")}
            icons = [file for file in res.glob("*-anydpi*/*.xml")]
            self.assertTrue(icons, name)
            for icon in icons:
                layers = {layer.tag: layer.get(ANDROID + "drawable") for layer in ET.parse(icon).getroot()}
                self.assertEqual(set(layers), {"background", "foreground", "monochrome"}, icon)
                for drawable in layers.values():
                    if not drawable.startswith("@android:"):
                        self.assertIn(drawable.lstrip("@"), files, icon)


if __name__ == "__main__":
    unittest.main()
