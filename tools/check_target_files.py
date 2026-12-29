#!/usr/bin/env python3
"""Check the finished target files of a build before anything is signed or uploaded.

Usage: check_target_files.py <nabu-target_files.zip> <build number>

- Every partition with files has its own build.prop with this build number. Android doesn't rebuild
  a file only because the number changed, so a partition can keep the one of an earlier build.
- No fingerprint contains another build number.
- The programs that talk to the coprocessors are there and are started. WLAN and the sensors don't
  work without them, see trim-vendor-keep.txt.

Not proven: that the programs work on the tablet.
"""
import re
import sys
import zipfile

# The partitions with files of this tablet. ab_partitions.txt in the target files has to list the same.
PARTITIONS = ("system", "system_ext", "product", "vendor", "odm")
IMAGES = ("boot", "dtbo", "vbmeta", "vendor_boot")
PROGRAMS = ("qrtr-ns", "pd-mapper", "rmt_storage", "tftp_server")
START_FILES = ("vendor.qti.rmt_storage.rc", "vendor.qti.tftp.rc")


def read_props(text):
    return dict(l.split("=", 1) for l in text.splitlines() if "=" in l and not l.lstrip().startswith("#"))


def check_versions(read, names, number):
    errors = []
    for partition in PARTITIONS:
        # vendor has its file in another place than the others.
        files = [f for f in (f"{partition.upper()}/{d}build.prop" for d in ("", "etc/")) if f in names]
        if not files:
            errors.append(f"{partition} has no build.prop")
        elif not any(f"ro.{partition}.build.version.incremental" in read_props(read(f)) for f in files):
            errors.append(f"{partition} has no build number")
    for name in sorted(n for n in names if n.endswith(("/build.prop", "/prop.default"))):
        wrong = [f"{key}={value}" for key, value in read_props(read(name)).items()
                 if re.fullmatch(r"ro\.(.+\.)?build\.version\.incremental", key) and value != number
                 or re.fullmatch(r"ro\.(.+\.)?build\.fingerprint", key) and f"/{number}:" not in value]
        if wrong:
            errors.append(f"{name} is not from build {number}: {', '.join(wrong)}")
    if "META/ab_partitions.txt" in names:
        listed = set(read("META/ab_partitions.txt").split())
        if listed != {*PARTITIONS, *IMAGES}:
            errors.append(f"the list of partitions has changed: {sorted(listed ^ {*PARTITIONS, *IMAGES})}")
    return errors


def check_programs(read, names):
    wanted = [f"VENDOR/bin/{p}" for p in PROGRAMS] + [f"VENDOR/etc/init/{f}" for f in START_FILES]
    errors = [f"{name} is missing" for name in wanted if name not in names]
    started = set()
    for name in names:
        if name.startswith("VENDOR/etc/init/") and name.endswith(".rc"):
            started.update(re.findall(r"^\s*service\s+\S+\s+(?:/system)?/vendor/bin/(\S+)", read(name), re.M))
    return errors + [f"no start file runs {p}" for p in PROGRAMS if p not in started]


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    path, number = sys.argv[1:]
    try:
        with zipfile.ZipFile(path) as archive:
            names = set(archive.namelist())

            def read(name):
                return archive.read(name).decode()

            errors = check_versions(read, names, number) + check_programs(read, names)
    except (OSError, ValueError, zipfile.BadZipFile) as error:
        sys.exit(f"error: can't read {path}: {error}")
    if errors:
        sys.exit("\n".join(f"error: {e}" for e in errors))
    print(f"target files checked: {len(PARTITIONS)} partitions of build {number}, "
          f"{len(PROGRAMS)} programs for the coprocessors")


if __name__ == "__main__":
    main()
