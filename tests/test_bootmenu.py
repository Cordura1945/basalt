#!/usr/bin/env python3
"""Tests of the boot menu that need neither an emulator nor the source tree of Android."""
import pathlib
import re
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import add_bootmenu  # noqa: E402

MENU = bytes(8) + add_bootmenu.MAGIC + bytes(4080)
UEFI = bytes(40) + b"_FVH" + bytes(1000)


def kernel(code0=0x14000400, code1=0, size=0x2001, image_size=0x100000):
    header = struct.pack("<IIQQQ24x4sI", code0, code1, 0x80000, image_size, 10, b"ARM\x64", 0)
    return header + b"K" * (size - len(header))


class AddBootmenu(unittest.TestCase):
    def test_layout(self):
        source = kernel()
        image = add_bootmenu.combine(source, MENU, add_bootmenu.firmware_volume(UEFI))
        menu = add_bootmenu.branch_target(struct.unpack_from("<I", image)[0])
        self.assertEqual(menu, 0x3000)
        entry, uefi, size = struct.unpack_from("<qQQ", image, menu + 16)
        self.assertEqual(menu + entry, 0x1000)
        self.assertEqual(image[menu + uefi:menu + uefi + size][:len(UEFI)], UEFI)
        self.assertEqual(size % 16, 0)
        self.assertEqual(image[4:len(source)], source[4:])

    def test_image_size_grows(self):
        image = add_bootmenu.combine(kernel(image_size=0x2001), MENU, add_bootmenu.firmware_volume(UEFI))
        self.assertGreaterEqual(struct.unpack_from("<Q", image, 16)[0], len(image))

    def test_efi_stub(self):
        mz = int.from_bytes(b"MZ\0\x91", "little")
        self.assertEqual(add_bootmenu.kernel_entry(kernel(mz, 0x14000400)), 0x1004)

    def test_rejects(self):
        uefi = add_bootmenu.firmware_volume(UEFI)
        twice = add_bootmenu.combine(kernel(), MENU, uefi)
        for name, args in {
            "compressed kernel": (b"\x1f\x8b" + bytes(100), MENU, uefi),
            "no branch": (kernel(code0=0), MENU, uefi),
            "menu added twice": (twice, MENU, uefi),
            "not a menu": (kernel(), bytes(4096), uefi),
            "reserved memory": (kernel(image_size=0x5700000), MENU, uefi),
        }.items():
            with self.subTest(name), self.assertRaises(SystemExit):
                add_bootmenu.combine(*args)
        for name, data in {"no volume": bytes(100), "too large": UEFI + bytes(0x300000)}.items():
            with self.subTest(name), self.assertRaises(SystemExit):
                add_bootmenu.firmware_volume(data)


class Keys(unittest.TestCase):
    def run_c(self, test, *sources, options=()):
        with tempfile.TemporaryDirectory() as directory:
            program = f"{directory}/test"
            subprocess.run(["cc", "-Wall", "-O1", "-DMOCK_MMIO", *options, "-o", program,
                            ROOT / "tests/bootmenu" / test, *(ROOT / "bootmenu" / s for s in sources)], check=True)
            result = subprocess.run([program], capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stdout)

    def test_keys(self):
        self.run_c("test_keys.c", "keys_nabu.c")

    def test_menu(self):
        self.run_c("test_menu.c", "menu.c")

    def test_picture(self):
        for turn in (90, 270):
            with self.subTest(turn):
                self.run_c("test_draw.c", options=[f"-DBR_TURN={turn}"])

    def test_same_direction_as_recovery(self):
        # Otherwise one of them is upside down.
        turn = re.search(r"#define BR_TURN (\d+)", (ROOT / "bootmenu/br_draw.h").read_text())[1]
        rotation = re.search(r"TARGET_RECOVERY_DEFAULT_ROTATION := (\w+)",
                             (ROOT / "device/basalt/nabu/board.mk").read_text())[1]
        self.assertEqual(rotation, {"90": "ROTATION_RIGHT", "270": "ROTATION_LEFT"}[turn])


if __name__ == "__main__":
    unittest.main()
