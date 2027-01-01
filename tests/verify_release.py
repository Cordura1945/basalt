#!/usr/bin/env python3
"""Check the signed images of a release before they're published or flashed.

Fails when
- vbmeta isn't signed with the given key or is signed with the public AOSP test key
- verification is disabled in vbmeta (flags other than 0)
- the rollback index doesn't match a security patch level
- a partition isn't covered by vbmeta or its content was changed
- kernel and ramdisk don't fit into the memory of the bootloader

Usage: verify_release.py --avbtool <avbtool.py> --avb-key <avb_pkmd.bin> <nabu-img.zip>
"""
import argparse
import hashlib
import re
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "tools"))
from check_boot_space import check as check_boot_space  # noqa: E402

PARTITIONS = {"boot", "dtbo", "odm", "product", "system", "system_ext", "vendor", "vendor_boot"}
# SHA-1 of external/avb/test/data/testkey_rsa{2048,4096,8192}.pem as printed by avbtool
TEST_KEYS = {"cdbb77177f731920bbe0a0f94f84d9038ae0617d",
             "2597c218aae470a130f61162feaae70afd97f011",
             "5227b569de003adc7f8ec3fc03e05dfbd969abad"}


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--avbtool", type=Path, required=True)
    parser.add_argument("--avb-key", type=Path, required=True)
    parser.add_argument("images", type=Path)
    args = parser.parse_args()
    avbtool = [sys.executable, str(args.avbtool.resolve())]
    errors = []

    with tempfile.TemporaryDirectory(dir=args.images.resolve().parent) as tmp:
        with zipfile.ZipFile(args.images) as z:
            names = {n for n in z.namelist() if re.fullmatch(r"\w+\.img", n)}
            missing = {f"{p}.img" for p in PARTITIONS | {"vbmeta"}} - names
            if missing:
                sys.exit(f"missing images: {', '.join(sorted(missing))}")
            z.extractall(tmp, names)

        vbmeta = Path(tmp) / "vbmeta.img"
        info = subprocess.run([*avbtool, "info_image", "--image", str(vbmeta)],
                              check=True, capture_output=True, text=True).stdout

        def field(name):
            return re.search(rf"^{name}:\s*(.*)$", info, re.M)[1]

        key = field(r"Public key \(sha1\)")
        if key != hashlib.sha1(args.avb_key.read_bytes()).hexdigest():
            errors.append(f"vbmeta is signed with another key ({key})")
        if key in TEST_KEYS:
            errors.append("vbmeta is signed with the public AOSP test key")
        if field("Algorithm") != "SHA256_RSA4096":
            errors.append(f"unexpected algorithm {field('Algorithm')}")
        if field("Flags") != "0":
            errors.append(f"verification is disabled, flags are {field('Flags')}")
        if "Chain Partition descriptor" in info:
            errors.append("vbmeta contains a chained partition")
        rollback = int(field("Rollback Index"))
        patch_level = time.strftime("%Y-%m-%d", time.gmtime(rollback))
        if not 1_700_000_000 < rollback < time.time() + 60 * 86400:
            errors.append(f"rollback index {rollback} is not a security patch date")

        covered = set(re.findall(r"^\s+Partition Name:\s+(\w+)$", info, re.M))
        for partition in sorted(PARTITIONS - covered):
            errors.append(f"{partition} is not covered by vbmeta")

        verify = subprocess.run([*avbtool, "verify_image", "--image", str(vbmeta)],
                                capture_output=True, text=True)
        if verify.returncode:
            errors.append("verify_image failed: " + (verify.stderr or verify.stdout).strip())

        images = []
        for name in ("boot.img", "vendor_boot.img"):
            with open(Path(tmp) / name, "rb") as image:
                images.append(image.read(8192))
        errors += check_boot_space(*images)

    print("\n".join(f"error: {e}" for e in errors))
    if errors:
        sys.exit(1)
    print(f"{len(covered)} partitions verified, security patch level {patch_level}")


if __name__ == "__main__":
    main()
