#!/usr/bin/env python3
"""Pin the current versions of the apps in device/basalt/apps/apps.lock.

Usage: update_apps.py

Takes the versions that F-Droid suggests. The index has to be signed with the known key of F-Droid,
and an APK has to have the same signer as before. Needs jarsigner and keytool (a JDK).
Look at the difference before you commit it, and run scripts/fetch-apps.sh and tests/test_apps.py.
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

LOCK = Path(__file__).resolve().parents[1] / "device/basalt/apps/apps.lock"
REPO = "https://f-droid.org/repo"
# SHA-256 of the certificate, https://f-droid.org/docs/Release_Channels_and_Signing_Keys/
SIGNER = "43238d512c1e5eb2d6569f4a3afbf5523418b82e0a3ed1552770abb9a9c9ccab"
ABI = "arm64-v8a"


def signed_entry(jar, signer=SIGNER):
    """Return entry.json, but only when the key of F-Droid signed the file."""
    def run(*command):
        return subprocess.run(command, check=True, text=True, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, env={**os.environ, "LC_ALL": "C"}).stdout
    if not re.search(r"^jar verified", run("jarsigner", "-J-Duser.language=en", "-verify", jar), re.MULTILINE):
        raise SystemExit("the index is not signed")
    certificates = run("keytool", "-J-Duser.language=en", "-printcert", "-jarfile", jar)
    found = {f.replace(":", "").lower() for f in re.findall(r"SHA256: ([0-9A-F:]{95})", certificates)}
    if found != {signer}:
        raise SystemExit(f"the index has an unknown signer: {found}")
    with zipfile.ZipFile(jar) as archive:
        # jarsigner accepts files without a signature, so the manifest has to name this one.
        if archive.namelist().count("entry.json") != 1 or \
                b"Name: entry.json" not in archive.read("META-INF/MANIFEST.MF"):
            raise SystemExit("entry.json is not signed")
        return json.loads(archive.read("entry.json"))


def newest(package, signer):
    """The newest version that is no preview, runs on the tablet and has the expected signer."""
    versions = []
    for version in package["versions"].values():
        manifest = version["manifest"]
        if version.get("releaseChannels") or ABI not in manifest.get("nativecode", [ABI]):
            continue
        if manifest["signer"]["sha256"] == [signer]:
            versions.append((manifest["versionCode"], version["file"]["sha256"]))
    return max(versions)


def updated(text, packages):
    lines = []
    for line in text.splitlines():
        if line and not line.startswith("#"):
            module, package, old, _, signer = line.split()
            code, sha256 = newest(packages[package], signer)
            if code < int(old):
                raise SystemExit(f"{package}: F-Droid only has the older version {code}")
            line = f"{module} {package} {code} {sha256} {signer}"
        lines.append(line)
    return "\n".join(lines) + "\n"


def main():
    with tempfile.TemporaryDirectory() as directory:
        jar = f"{directory}/entry.jar"
        urllib.request.urlretrieve(f"{REPO}/entry.jar", jar)
        index = signed_entry(jar)["index"]
    with urllib.request.urlopen(REPO + index["name"]) as response:
        data = response.read()
    if hashlib.sha256(data).hexdigest() != index["sha256"]:
        raise SystemExit("the index doesn't match its signature")
    LOCK.write_text(updated(LOCK.read_text(), json.loads(data)["packages"]))


if __name__ == "__main__":
    sys.exit(main())
