#!/usr/bin/env python3
"""Tests that generate-keys.sh really encrypts the signing keys with the given passphrase.

Runs in a source tree with only the parts that the script needs. make_key is replaced, it
comes from a very large project.

Usage: AVB=<external/avb> SCRIPT=<script of GrapheneOS> python3 -m unittest tests/test_generate_keys.py
"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

AVB = Path(os.environ["AVB"]).resolve()
SCRIPT = Path(os.environ["SCRIPT"]).resolve()
GENERATE = Path(__file__).resolve().parent.parent / "scripts/generate-keys.sh"
PASSPHRASE = "correct horse"
MAKE_KEY = """#!/bin/bash
openssl req -x509 -newkey rsa:2048 -nodes -subj "$2" -keyout "$1.pem" -out "$1.x509.pem" 2> /dev/null
openssl pkcs8 -topk8 -nocrypt -in "$1.pem" -outform DER -out "$1.pk8"
rm "$1.pem"
exit 1
"""


class GenerateKeys(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / ".repo").mkdir()
        (self.root / "external").mkdir()
        (self.root / "external/avb").symlink_to(AVB)
        (self.root / "script").symlink_to(SCRIPT)
        make_key = self.root / "development/tools/make_key"
        make_key.parent.mkdir(parents=True)
        make_key.write_text(MAKE_KEY)
        make_key.chmod(0o755)

    def generate(self, first, second):
        return subprocess.run([GENERATE, self.root], input=f"{first}\n{second}\n",
                              capture_output=True, text=True)

    def opens(self, key, passphrase):
        form = "DER" if key.suffix == ".pk8" else "PEM"
        return subprocess.run(["openssl", "pkcs8", "-inform", form, "-in", key, "-out", os.devnull,
                               "-passin", f"pass:{passphrase}"], capture_output=True).returncode == 0

    def test_keys_are_encrypted(self):
        result = self.generate(PASSPHRASE, PASSPHRASE)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        keys = self.root / "keys/nabu"
        private = [*keys.glob("*.pk8"), keys / "avb.pem"]
        self.assertEqual(len(private), 10)
        for key in private:
            with self.subTest(key=key.name):
                self.assertTrue(self.opens(key, PASSPHRASE), "the passphrase doesn't open the key")
                self.assertFalse(self.opens(key, ""), "an empty passphrase opens the key")

    def test_different_passphrases(self):
        result = self.generate(PASSPHRASE, "something else")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("the passphrases are different", result.stderr)
        self.assertFalse((self.root / "keys").exists())


if __name__ == "__main__":
    unittest.main()
