#!/usr/bin/env python3
"""Compare the proprietary files with an extracted official Xiaomi firmware.

The files in vendor/xiaomi come from the TheMuppets repositories. This shows which of them
are byte-identical to the firmware from Xiaomi. Files that the device tree modifies on
purpose (extract-files.py) are listed as different.

Usage: verify_blobs.py <firmware root with vendor/, system/, ...> <vendor tree>...
"""
import argparse
import hashlib
import sys
from pathlib import Path


def sha256(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("firmware", type=Path)
    parser.add_argument("trees", type=Path, nargs="+")
    args = parser.parse_args()

    counts = {"identical": 0, "different": 0, "missing": 0}
    for tree in args.trees:
        root = tree / "proprietary"
        if not root.is_dir():
            sys.exit(f"{root} doesn't exist")
        for blob in sorted(p for p in root.rglob("*") if p.is_file()):
            relative = blob.relative_to(root)
            candidates = [args.firmware / relative, args.firmware / "system" / relative]
            original = next((c for c in candidates if c.is_file()), None)
            if original is None:
                state = "missing"
            elif sha256(original) == sha256(blob):
                state = "identical"
            else:
                state = "different"
            counts[state] += 1
            if state != "identical":
                print(f"{state:10} {relative}")
    print(", ".join(f"{v} {k}" for k, v in counts.items()))


if __name__ == "__main__":
    main()
