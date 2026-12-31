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
OWN_APPS = {
    "basalt.home": LOOK / "home",
    "basalt.note": ROOT / "device/basalt/note",
    "basalt.weather": ROOT / "device/basalt/weather",
}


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
        """nabu.mk includes the directories, so sync.sh has to copy them."""
        for name in ("look", "weather"):
            self.assertIn(f"device/basalt/{name}/{name}.mk",
                          (ROOT / "device/basalt/nabu/nabu.mk").read_text())
            self.assertRegex((ROOT / "scripts/sync.sh").read_text(),
                             rf"for dir in [^;]*\b{name}\b[^;]*;")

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
        """The classes in the manifests and on the home screen exist."""
        declared = {}
        for package, directory in OWN_APPS.items():
            root = directory / "src" / package.replace(".", "/")
            declared[package] = {
                package + element.get(ANDROID + "name")
                for element in ET.parse(directory / "AndroidManifest.xml").iter()
                if element.tag in ("activity", "receiver", "service")}
            for name in declared[package]:
                self.assertTrue((root / (name.rpartition(".")[2] + ".java")).is_file(), name)
        for item in ET.parse(LOOK / "home/res/xml/partner_default_layout.xml").getroot():
            package = item.get(LAUNCHER + "packageName")
            if package.startswith("basalt."):
                self.assertIn(item.get(LAUNCHER + "className"), declared[package])

    def test_widget_settings(self):
        """An activity that is missing here would make the widget impossible to add."""
        for package, directory in OWN_APPS.items():
            activities = {package + element.get(ANDROID + "name") for element in
                          ET.parse(directory / "AndroidManifest.xml").iter("activity")}
            for file in directory.glob("res/xml/*widget.xml"):
                name = ET.parse(file).getroot().get(ANDROID + "configure")
                if name:
                    self.assertIn(name, activities)

    def test_permissions(self):
        """Only the weather and the notes reach the network, and nothing asks for the location."""
        network = {"android.permission.INTERNET"}
        expected = {
            "basalt.home": set(),
            "basalt.note": network,
            "basalt.weather": network | {"android.permission.ACCESS_NETWORK_STATE"},
        }
        for package, directory in OWN_APPS.items():
            asked = {element.get(ANDROID + "name")
                     for element in ET.parse(directory / "AndroidManifest.xml").iter()
                     if element.tag.startswith("uses-permission")}
            self.assertEqual(asked, expected[package])

    def test_fonts(self):
        """Every font in fonts_customization.xml is installed, and every family that is used exists."""
        families = ET.parse(LOOK / "fonts/fonts_customization.xml").getroot()
        for font in families.iter("font"):
            self.assertIn(f'filename: "{font.text.strip()}"', (LOOK / "fonts/Android.bp").read_text())
        names = {element.get("name") for element in families} | {"serif"}  # The last is in AOSP
        for directory in OWN_APPS.values():
            for file in directory.glob("res/values/styles.xml"):
                for item in ET.parse(file).iter("item"):
                    if item.get("name") == "android:fontFamily":
                        self.assertIn(item.text, names, file)

    def test_translations(self):
        """German has every text, and the dark theme every colour."""
        for package, directory in OWN_APPS.items():
            for kind, other, tag in (("strings", "values-de", "string"),
                                     ("colors", "values-night", "color")):
                plain, special = (
                    {element.get("name") for element in ET.parse(
                        directory / "res" / values / f"{kind}.xml").iter(tag)
                     if element.get("translatable") != "false"}
                    for values in ("values", other))
                self.assertEqual(plain, special, package)

    def test_icons(self):
        """Every icon has all three layers, every layer a file, and both themes their colours."""
        overlays = sorted(file.parent.name for file in LOOK.glob("icons/*/AndroidManifest.xml"))
        self.assertGreater(len(overlays), 0)
        for name in overlays:
            res = LOOK / "icons" / name / "res"
            files = {f"{file.parent.name.partition('-')[0]}/{file.stem}" for file in res.glob("*/*")}
            icons = [file for file in res.glob("*-anydpi*/*.xml")]
            self.assertTrue(icons, name)
            self.assertIn("values-night/colors.xml",
                          {f"{file.parent.name}/{file.name}" for file in res.glob("*/*")}, name)
            for icon in icons:
                layers = {layer.tag: layer.get(ANDROID + "drawable") for layer in ET.parse(icon).getroot()}
                self.assertEqual(set(layers), {"background", "foreground", "monochrome"}, icon)
                for drawable in layers.values():
                    if not drawable.startswith("@android:"):
                        self.assertIn(drawable.lstrip("@"), files, icon)


if __name__ == "__main__":
    unittest.main()
