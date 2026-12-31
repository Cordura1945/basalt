#!/usr/bin/env python3
"""Checks the preinstalled apps. With APPS=<directory of fetch-apps.sh> also the APKs themselves,
that needs aapt, apksigner and zipalign."""
import hashlib
import importlib.util
import json
import os
import re
import subprocess
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APPS = ROOT / "device/basalt/apps"
BLUEPRINT = (APPS / "Android.bp").read_text()
LOCK = [line.split() for line in (APPS / "apps.lock").read_text().splitlines()
        if line and not line.startswith("#")]
APKS = os.environ.get("APPS")
# F-Droid, https://f-droid.org/docs/Release_Channels_and_Signing_Keys/
FDROID = "43238d512c1e5eb2d6569f4a3afbf5523418b82e0a3ed1552770abb9a9c9ccab"
# https://guardianproject.info/fdroid/, also in KnownRepos.kt of F-Droid
GUARDIAN = "b7c2eefd8dac7806af67dfcd92eb18126bc08312a7f2d6f3862e46013c7a6135"

spec = importlib.util.spec_from_file_location("update_apps", ROOT / "tools/update_apps.py")
update_apps = importlib.util.module_from_spec(spec)
spec.loader.exec_module(update_apps)


def module(name):
    return re.search(r'^\w+ \{\n    name: "%s",\n.*?^\}' % re.escape(name), BLUEPRINT, re.M | re.S)[0]


class Files(unittest.TestCase):
    def test_lock(self):
        for line in LOCK:
            self.assertEqual(len(line), 5, line)
            self.assertRegex(line[2], r"^\d+$")
            self.assertRegex(line[3], r"^[0-9a-f]{64}$")
            self.assertRegex(line[4], r"^[0-9a-f]{64}$")

    def test_modules(self):
        """Everything in apps.mk exists, and every pinned app is installed without privileges."""
        installed = re.findall(r"^    (\S+)", (APPS / "apps.mk").read_text(), re.M)
        names = [line[0] for line in LOCK]
        self.assertEqual(sorted(installed), sorted(names + ["BasaltFDroidRepos"]))
        for name, package, *_ in LOCK:
            text = module(name)
            self.assertIn(f'package_name: "{package}"', text)
            self.assertIn(f'apk: "prebuilt/{name}.apk"', text)
            self.assertIn("preprocessed: true", text)
            self.assertIn("product_specific: true", text)
        self.assertNotIn("privileged", BLUEPRINT)

    def test_copied_into_the_tree(self):
        self.assertIn("device/basalt/apps/apps.mk", (ROOT / "device/basalt/nabu/nabu.mk").read_text())
        sync = (ROOT / "scripts/sync.sh").read_text()
        self.assertRegex(sync, r"for dir in [^;]*\bapps\b[^;]*;")
        self.assertIn('fetch-apps.sh" device/basalt/apps/prebuilt', sync)

    def test_repositories(self):
        repos = json.loads((APPS / "additional_repos.json").read_text())
        self.assertEqual([repo["address"] for repo in repos], ["https://guardianproject.info/fdroid/repo"])
        self.assertEqual(hashlib.sha256(bytes.fromhex(repos[0]["certificate"])).hexdigest(), GUARDIAN)
        # The fields that F-Droid requires, RepoPreLoader.kt
        self.assertLessEqual({"name", "address", "description", "certificate", "enabled"}, set(repos[0]))
        self.assertEqual(update_apps.SIGNER, FDROID)


class Update(unittest.TestCase):
    @staticmethod
    def version(code, signer="a", **more):
        return {"manifest": {"versionCode": code, "signer": {"sha256": [signer]}, **more.pop("manifest", {})},
                "file": {"sha256": f"sum{code}"}, **more}

    def test_choice(self):
        versions = [self.version(1), self.version(2), self.version(3, releaseChannels=["Beta"]),
                    self.version(4, signer="b"), self.version(5, manifest={"nativecode": ["x86"]})]
        package = {"versions": dict(enumerate(versions))}
        self.assertEqual(update_apps.newest(package, "a"), (2, "sum2"))
        text = "# note\nModule app 1 old a\n"
        self.assertEqual(update_apps.updated(text, {"app": package}), "# note\nModule app 2 sum2 a\n")
        with self.assertRaises(SystemExit):
            update_apps.updated(text.replace(" 1 ", " 9 "), {"app": package})


@unittest.skipUnless(APKS, "APPS is not set")
class Apks(unittest.TestCase):
    def test_apks(self):
        for name, package, version, sha256, signer in LOCK:
            with self.subTest(name):
                apk = Path(APKS) / f"{name}.apk"
                self.assertEqual(hashlib.sha256(apk.read_bytes()).hexdigest(), sha256)
                badging = subprocess.run(["aapt", "dump", "badging", apk], check=True, text=True,
                                         capture_output=True).stdout
                self.assertIn(f"package: name='{package}' versionCode='{version}'", badging)
                certificates = subprocess.run(["apksigner", "verify", "--print-certs", apk], check=True,
                                              text=True, capture_output=True).stdout
                self.assertEqual(re.findall(r"^Signer .*certificate SHA-256 digest: (\w+)$", certificates,
                                            re.M), [signer])
                # The same as check_prebuilt_presigned_apk.py in Soong
                aligned = subprocess.run(["zipalign", "-c", "-p", "4", apk], stdout=subprocess.DEVNULL)
                self.assertEqual(aligned.returncode, 0)
                with zipfile.ZipFile(apk) as archive:
                    libraries = [i for i in archive.infolist()
                                 if i.filename.startswith("lib/") and i.filename.endswith(".so")]
                compressed = any(i.compress_type for i in libraries)
                self.assertEqual(compressed, "skip_preprocessed_apk_checks: true" in module(name))
                if compressed:
                    inside = sorted(Path(i.filename).stem for i in libraries
                                    if i.filename.startswith("lib/arm64-v8a/"))
                    self.assertEqual(sorted(f.stem for f in (Path(APKS) / name).iterdir()), inside)
                    self.assertEqual(sorted(re.findall(rf'"{name}-([^"]+)"', module(name))), inside)


if __name__ == "__main__":
    unittest.main()
