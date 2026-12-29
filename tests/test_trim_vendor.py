#!/usr/bin/env python3
"""Tests tools/trim_vendor.py with a small copy of the vendor files.

The programs that talk to the coprocessors were removed once, and WLAN could not have worked. Two of
them are started by files of the device tree, two by files of the vendor tree. The cases come from a
review by ChatGPT (December 2026).

Usage: python3 -m unittest tests/test_trim_vendor.py
"""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROGRAMS = ["qrtr-ns", "pd-mapper", "tftp_server", "rmt_storage", "ATFWD-daemon"]
START_FILES = ["vendor.qti.tftp.rc", "vendor.qti.rmt_storage.rc", "unused.rc"]


class TrimVendor(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name).resolve()
        self.files = [f"vendor/bin/{p}" for p in PROGRAMS] + [f"vendor/etc/init/{f}" for f in START_FILES]
        self.keep = [f for f in self.files if "ATFWD" not in f and "unused" not in f]
        shutil.copy(ROOT / "tools/trim_vendor.py", self.write("tools/trim_vendor.py", ""))
        self.write("tools/trim-vendor-sections.txt", "RIL | reason\n")
        self.write("tools/trim-vendor-unused-services.txt", "vendor/bin/ATFWD-daemon | reason\n")
        self.write("device/proprietary-files.txt", "\n".join(["# RIL", *self.files]) + "\n")
        self.write("device/proprietary-files-fm.txt", "# FM\n")
        self.write("device/init.qcom.rc", "service a /vendor/bin/qrtr-ns -f\nservice b /system/vendor/bin/pd-mapper\n"
                   "service c /vendor/bin/ATFWD-daemon\n")
        for name in self.files:
            self.write(f"vendor/proprietary/{name}", "a program")
        for name, program in zip(START_FILES, ("tftp_server", "rmt_storage", "not-there")):
            self.write(f"vendor/proprietary/vendor/etc/init/{name}", f"service d /vendor/bin/{program}\n")
        self.write("vendor/Android.bp", "\n".join(
            f'cc_prebuilt_binary {{\n    name: "{p}",\n    srcs: ["proprietary/vendor/bin/{p}"],\n}}\n' for p in PROGRAMS))
        self.write("vendor/sm8150-common-vendor.mk", "PRODUCT_PACKAGES += \\\n    " + " \\\n    ".join(PROGRAMS)
                   + "\n\nPRODUCT_COPY_FILES += \\\n    " + " \\\n    ".join(
                       f"vendor/xiaomi/sm8150-common/proprietary/vendor/etc/init/{f}:$(TARGET_COPY_OUT_VENDOR)/etc/init/{f}"
                       for f in START_FILES) + "\n")
        (self.dir / "tablet/proprietary").mkdir(parents=True)

    def write(self, path, text):
        path = self.dir / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def trim(self, without=None):
        self.write("tools/trim-vendor-keep.txt", "\n".join(f for f in self.keep if f != without) + "\n")
        return subprocess.run([sys.executable, "-B", self.dir / "tools/trim_vendor.py", *(self.dir / d for d in ("device", "vendor", "tablet"))],
                              capture_output=True, text=True, timeout=30)

    def assertRefused(self, result, message):
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(message, result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_only_unused_files_are_removed(self):
        result = self.trim()
        self.assertEqual(result.returncode, 0, result.stderr)
        installed = (self.dir / "vendor/sm8150-common-vendor.mk").read_text()
        for name in PROGRAMS + START_FILES:
            self.assertEqual(name in installed, name not in ("ATFWD-daemon", "unused.rc"), name)

    def test_started_programs_have_to_stay(self):
        for program in PROGRAMS[:4]:
            with self.subTest(program):
                self.assertRefused(self.trim(f"vendor/bin/{program}"),
                                   f"does not match the start files: ['vendor/bin/{program}']")

    def test_start_file_of_the_tablet_tree(self):
        self.write("tablet/proprietary/vendor/etc/init/x.rc", "service x /vendor/bin/ATFWD-daemon\n")
        self.assertEqual(self.trim().returncode, 0)
        self.write("tools/trim-vendor-unused-services.txt", "")
        self.assertRefused(self.trim(), "vendor/bin/ATFWD-daemon")

    def test_damaged_program(self):
        path = self.dir / "vendor/proprietary/vendor/bin/tftp_server"
        path.write_bytes(b"\x7fELF\x02" + bytes(8))
        self.assertRefused(self.trim(), f"readelf can't read {path}")


if __name__ == "__main__":
    unittest.main()
