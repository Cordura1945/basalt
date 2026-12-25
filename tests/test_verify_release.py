#!/usr/bin/env python3
"""Tests verify_release.py with small images, one good release and several bad ones.

Usage: AVB=<external/avb> python3 -m unittest tests/test_verify_release.py
"""
import os
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

AVB = Path(os.environ["AVB"]).resolve()
AVBTOOL = [sys.executable, str(AVB / "avbtool.py")]
VERIFY = Path(__file__).resolve().parent / "verify_release.py"
PARTITIONS = ["boot", "dtbo", "odm", "product", "system", "system_ext", "vendor", "vendor_boot"]
ROLLBACK = "1796428800"  # 2026-12-05


class VerifyRelease(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls.tmp.name)
        subprocess.run(["openssl", "genrsa", "-out", cls.dir / "own.pem", "4096"],
                       check=True, capture_output=True)
        subprocess.run([*AVBTOOL, "extract_public_key", "--key", cls.dir / "own.pem",
                        "--output", cls.dir / "own.bin"], check=True)
        for name in PARTITIONS:
            image = cls.dir / f"{name}.img"
            image.write_bytes(os.urandom(64 * 4096))
            subprocess.run([*AVBTOOL, "add_hash_footer", "--image", image, "--partition_name", name,
                            "--partition_size", str(128 * 4096)], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def release(self, key=None, flags="0", rollback=ROLLBACK, skip=None, damage=None):
        command = [*AVBTOOL, "make_vbmeta_image", "--output", self.dir / "vbmeta.img",
                   "--key", key or self.dir / "own.pem", "--algorithm", "SHA256_RSA4096",
                   "--rollback_index", rollback, "--flags", flags]
        for name in PARTITIONS:
            if name != skip:
                command += ["--include_descriptors_from_image", self.dir / f"{name}.img"]
        subprocess.run(command, check=True)
        archive = self.dir / "img.zip"
        with zipfile.ZipFile(archive, "w") as z:
            for name in [*PARTITIONS, "vbmeta"]:
                data = bytearray((self.dir / f"{name}.img").read_bytes())
                if name == damage:
                    data[5000] ^= 1
                z.writestr(f"{name}.img", bytes(data))
        return subprocess.run([sys.executable, VERIFY, "--avbtool", AVB / "avbtool.py",
                               "--avb-key", self.dir / "own.bin", archive],
                              capture_output=True, text=True)

    def assertRejected(self, result, message):
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(message, result.stdout)

    def test_good_release(self):
        result = self.release()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("8 partitions verified, security patch level 2026-12-05", result.stdout)

    def test_test_key(self):
        result = self.release(key=AVB / "test/data/testkey_rsa4096.pem")
        self.assertRejected(result, "public AOSP test key")

    def test_disabled_verification(self):
        self.assertRejected(self.release(flags="3"), "verification is disabled, flags are 3")

    def test_missing_partition(self):
        self.assertRejected(self.release(skip="vendor"), "vendor is not covered")

    def test_changed_partition(self):
        self.assertRejected(self.release(damage="system"), "verify_image failed")

    def test_no_rollback_index(self):
        self.assertRejected(self.release(rollback="0"), "not a security patch date")


if __name__ == "__main__":
    unittest.main()
