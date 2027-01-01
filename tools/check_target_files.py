#!/usr/bin/env python3
"""Check a finished build before it is signed or uploaded.

Usage: check_target_files.py <releases/build number> [user|userdebug]

- The name of the directory, build-info.txt and every partition in the target files have the same build
  number and variant. Android doesn't rebuild a file only because the number changed, so a partition can
  keep the one of an earlier build. With the second argument, it has to be this variant.
- A user build has its debug settings turned off.
- The programs that talk to the coprocessors are there and are started. WLAN and the sensors don't
  work without them, see trim-vendor-keep.txt.
- Kernel and ramdisk fit into the memory of the bootloader, see check_boot_space.py.

Not proven: that the programs work on the tablet.
"""
import re
import struct
import sys
import zipfile
from pathlib import Path

from check_boot_space import check as check_boot_space

# The partitions with files of this tablet. ab_partitions.txt in the target files has to list the same.
PARTITIONS = ("system", "system_ext", "product", "vendor", "odm")
IMAGES = ("boot", "dtbo", "vbmeta", "vendor_boot")
# What gen_build_prop.py of Android sets in a user build
USER_SETTINGS = {"ro.debuggable": "0", "ro.force.debuggable": "0", "ro.secure": "1", "ro.adb.secure": "1"}
PROGRAMS = ("qrtr-ns", "pd-mapper", "rmt_storage", "tftp_server")
START_FILES = ("vendor.qti.rmt_storage.rc", "vendor.qti.tftp.rc")


def read_props(text):
    return dict(l.split("=", 1) for l in text.splitlines() if "=" in l and not l.lstrip().startswith("#"))


def check_versions(read, names, number, variant):
    errors = []
    settings = USER_SETTINGS if variant == "user" else {}

    def fits(key, value):
        if re.fullmatch(r"ro\.(.+\.)?build\.version\.incremental", key):
            return value == number
        if re.fullmatch(r"ro\.(.+\.)?build\.type", key):
            return value == variant
        if re.fullmatch(r"ro\.(.+\.)?build\.fingerprint", key):
            return f"/{number}:{variant}/" in value
        return value == settings.get(key, value)

    for partition in PARTITIONS:
        # system and vendor have their file in another place than the others.
        files = [f for f in (f"{partition.upper()}/{d}build.prop" for d in ("", "etc/")) if f in names]
        props = {key: value for f in files for key, value in read_props(read(f)).items()}
        if not files:
            errors.append(f"{partition} has no build.prop")
            continue
        for key, name in (("version.incremental", "build number"), ("type", "variant"), ("fingerprint", "fingerprint")):
            if f"ro.{partition}.build.{key}" not in props:
                errors.append(f"{partition} has no {name}")
        if partition == "system":
            errors += [f"system doesn't set {key}" for key in settings if key not in props]
    for name in sorted(n for n in names if n.endswith(("/build.prop", "/prop.default"))):
        wrong = [f"{key}={value}" for key, value in read_props(read(name)).items() if not fits(key, value)]
        if wrong:
            errors.append(f"{name} is not from build {number} ({variant}): {', '.join(wrong)}")
    if "META/ab_partitions.txt" not in names:
        errors.append("the list of partitions is missing")
    else:
        listed = set(read("META/ab_partitions.txt").split())
        if listed != {*PARTITIONS, *IMAGES}:
            errors.append(f"the list of partitions has changed: {sorted(listed ^ {*PARTITIONS, *IMAGES})}")
    return errors


def check_kernel_version(read, names):
    """NetBpfLoad of Android 17 QPR2 stops below 5.15, and the system restarts. It reads this property."""
    texts = [read(n) for n in sorted(names) if re.fullmatch(r"PRODUCT/(etc/)?build\.prop", n)]
    version = read_props("\n".join(texts)).get("ro.bpf.kver_override", "")
    found = re.match(r"(\d+)\.(\d+)\.\d+$", version)
    if found and (int(found[1]), int(found[2])) >= (5, 15):
        return []
    return [f"ro.bpf.kver_override is {version or 'not set'}, the network programs need at least 5.15"]


def is_program(data):
    """Whether this is a complete 64-bit ARM program."""
    if len(data) < 64 or data[:6] != b"\x7fELF\x02\x01" or struct.unpack_from("<H", data, 18)[0] != 183:
        return False
    segments, = struct.unpack_from("<Q", data, 32)
    size, count = struct.unpack_from("<HH", data, 54)
    if not count or size != 56 or segments + size * count > len(data):
        return False
    # Start and length in the file of every segment
    return all(sum(struct.unpack_from("<Q", data, segments + i * size + at)[0] for at in (8, 32)) <= len(data)
               for i in range(count))


def check_programs(archive, read, names):
    wanted = [f"VENDOR/bin/{p}" for p in PROGRAMS] + [f"VENDOR/etc/init/{f}" for f in START_FILES]
    errors = [f"{name} is missing" for name in wanted if name not in names]
    errors += [f"{name} is not a complete program for this tablet" for name in wanted[:len(PROGRAMS)]
               if name in names and not is_program(archive.read(name))]
    started = set()
    for name in names:
        if name.startswith("VENDOR/etc/init/") and name.endswith(".rc"):
            started.update(re.findall(r"^\s*service\s+\S+\s+(?:/system)?/vendor/bin/(\S+)", read(name), re.M))
    return errors + [f"no start file runs {p}" for p in PROGRAMS if p not in started]


def check_boot(archive, names):
    images = []
    for name in ("IMAGES/boot.img", "IMAGES/vendor_boot.img"):
        if name not in names:
            return [f"{name} is missing"]
        with archive.open(name) as image:
            images.append(image.read(8192))
    return check_boot_space(*images)


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    release = Path(sys.argv[1])
    path = release / "nabu-target_files.zip"
    try:
        info = read_props((release / "build-info.txt").read_text())
        number, variant = info.get("BUILD_NUMBER"), info.get("VARIANT")
        if number != release.name:
            sys.exit(f"error: {release} contains build {number}")
        if variant not in sys.argv[2:] + ["user", "userdebug"] * (len(sys.argv) == 2):
            sys.exit(f"error: {release} is a {variant} build")
        with zipfile.ZipFile(path) as archive:
            names = set(archive.namelist())

            def read(name):
                return archive.read(name).decode()

            errors = check_versions(read, names, number, variant) + check_programs(archive, read, names)
            errors += check_kernel_version(read, names) + check_boot(archive, names)
    except (OSError, ValueError, zipfile.BadZipFile) as error:
        sys.exit(f"error: can't read {path}: {error}")
    if errors:
        sys.exit("\n".join(f"error: {e}" for e in errors))
    print(f"target files checked: {len(PARTITIONS)} partitions of build {number} ({variant}), "
          f"{len(PROGRAMS)} programs for the coprocessors")


if __name__ == "__main__":
    main()
