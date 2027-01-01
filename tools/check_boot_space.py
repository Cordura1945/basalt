#!/usr/bin/env python3
"""Check that kernel, ramdisk and device tree fit into the memory Xiaomi's bootloader reserves for them.

Usage: check_boot_space.py <boot.img> <vendor_boot.img>

The bootloader of firmware OS1.0.6.0 (abl.elf) puts all three into one area. The ramdisk is at its end, the
device tree gets 2 MiB in front of it, the kernel starts 512 KiB after the beginning. If the kernel with the
memory it clears at the start (image_size in its header) reaches the device tree, the bootloader stops with
"DTB header can get corrupted due to runtime kernel size", and the tablet only shows FASTBOOT.

Not proven: that the tablet starts. The bootloader and the kernel check more than this.
"""
import struct
import sys
from pathlib import Path

# abl.elf has this as its default. xbl_config.elf reserves 0x5700000, the smaller one leaves room for small changes.
AREA = 0x5600000
KERNEL_OFFSET = 0x80000
DEVICE_TREE = 0x200000
PAGE = 4096


def boot_space(boot, vendor_boot):
    """Free bytes, negative if it doesn't fit. Needs the beginning of both images, two pages are enough."""
    if len(boot) < 2 * PAGE or boot[:8] != b"ANDROID!" or struct.unpack_from("<I", boot, 40)[0] != 3:
        raise ValueError("boot.img has no header of version 3")
    magic, version, page = struct.unpack_from("<8sII", vendor_boot)
    if magic != b"VNDRBOOT" or version != 3 or page != PAGE:
        raise ValueError("vendor_boot.img has no header of version 3")
    if boot[PAGE + 56:PAGE + 60] != b"ARMd":
        raise ValueError("the kernel is not an uncompressed arm64 image")
    kernel, = struct.unpack_from("<Q", boot, PAGE + 16)
    ramdisk = struct.unpack_from("<I", boot, 12)[0] + struct.unpack_from("<I", vendor_boot, 24)[0]
    ramdisk = -(-ramdisk // PAGE) * PAGE + PAGE
    return AREA - ramdisk - DEVICE_TREE - PAGE - KERNEL_OFFSET - kernel


def check(boot, vendor_boot):
    """Returns a list of errors."""
    try:
        free = boot_space(boot, vendor_boot)
    except (ValueError, struct.error) as error:
        return [f"can't check the space for the bootloader: {error}"]
    return [f"kernel and ramdisk are {-free} bytes too big for the bootloader"] if free < 0 else []


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    images = [Path(name).read_bytes()[:2 * PAGE] for name in sys.argv[1:]]
    errors = check(*images)
    if errors:
        sys.exit("\n".join(f"error: {e}" for e in errors))
    print(f"kernel and ramdisk fit, {boot_space(*images)} bytes are free")


if __name__ == "__main__":
    main()
