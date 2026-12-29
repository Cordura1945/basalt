#!/usr/bin/env python3
"""Add the boot menu and the UEFI for Windows to a kernel Image.

The result is an Image again: kernel, menu, UEFI. Only the first instruction of the kernel and the
menu's own header are changed. It has to be used before boot.img is built, so that the hash in
vbmeta covers everything.

Usage: add_bootmenu.py --kernel Image --menu bootmenu.bin --uefi UEFI.img --uefi-sha256 HASH --output Image.menu

--uefi is a release image of the UEFI port (boot image, header version 0 to 2) or a raw firmware volume.
"""
import argparse
import hashlib
import struct
import sys
import zlib

PAGE = 4096
MAGIC = b"BASALTBM"
UEFI_BASE = 0x9FC00000
UEFI_MAX = 0x300000          # "UEFI FD" in the memory map of the port, the next region follows directly
KERNEL_LOAD = 0x80080000     # used by the bootloader for this header (text_offset 0x80000)
RESERVED = 0x85700000        # hypervisor


def fail(message):
    sys.exit(f"add_bootmenu: {message}")


def align(data, size):
    return data + bytes(-len(data) % size)


def branch_target(word):
    """Offset in bytes of an unconditional arm64 branch, or None."""
    if word >> 26 != 0b000101:
        return None
    imm = word & 0x3FFFFFF
    return (imm - (1 << 26) if imm >> 25 else imm) * 4


def kernel_entry(kernel):
    if len(kernel) < 64 or kernel[56:60] != b"ARM\x64":
        fail("the kernel is not an uncompressed arm64 Image")
    code0, code1 = struct.unpack_from("<II", kernel)
    entry = branch_target(code0)
    if entry is None and kernel[:2] == b"MZ":       # EFI stub: the branch is the second instruction
        entry = branch_target(code1)
        entry = None if entry is None else entry + 4
    if entry is None or not 0 < entry < len(kernel):
        fail("no branch at the start of the kernel")
    if kernel.count(MAGIC):
        fail("the kernel already has a boot menu")
    return entry


def firmware_volume(data):
    """Return the firmware volume (FD) from a boot image or from the raw file."""
    if data[:8] == b"ANDROID!":
        size, page, version = (struct.unpack_from("<I", data, o)[0] for o in (8, 36, 40))
        if version > 2:
            fail(f"boot image header version {version} isn't supported for the UEFI")
        data = data[page:page + size]
        if data[:2] == b"\x1f\x8b":
            unpacker = zlib.decompressobj(31)
            data = unpacker.decompress(data, 64 << 20)
        base, size = struct.unpack_from("<QQ", data, 8)
        if data[56:60] != b"ARM\x64" or base != UEFI_BASE:
            fail("the UEFI image isn't built for 0x9fc00000")
        start = data.find(b"_FVH") - 40
        if start < 64 or start > PAGE or len(data) != start + size:
            fail("no firmware volume behind the loader of the UEFI image")
        data = data[start:]
    if data[40:44] != b"_FVH" or not 0 < len(data) <= UEFI_MAX:
        fail("the UEFI is not a firmware volume or is too large")
    return align(data, 16)


def combine(kernel, menu, uefi):
    entry = kernel_entry(kernel)
    if menu[8:16] != MAGIC or len(menu) % PAGE:
        fail("this is not a boot menu")
    menu_offset = len(align(kernel, PAGE))
    uefi_offset = menu_offset + len(menu)
    image = bytearray(align(kernel, PAGE) + menu + uefi)
    struct.pack_into("<I", image, 0, 0x14000000 | menu_offset // 4)
    struct.pack_into("<qQQ", image, menu_offset + 16, entry - menu_offset, len(menu), len(uefi))
    # The kernel's own memory (image_size) may be larger than the file, it must not shrink.
    image_size = max(struct.unpack_from("<Q", kernel, 16)[0], len(align(image, PAGE)))
    struct.pack_into("<Q", image, 16, image_size)
    if KERNEL_LOAD + image_size > RESERVED:
        fail("the kernel would reach into reserved memory")
    return bytes(image)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ("kernel", "menu", "uefi", "uefi-sha256", "output"):
        parser.add_argument(f"--{name}", required=True)
    args = parser.parse_args()
    kernel, menu, uefi = (open(path, "rb").read() for path in (args.kernel, args.menu, args.uefi))
    if hashlib.sha256(uefi).hexdigest() != args.uefi_sha256.lower():
        fail("the UEFI doesn't have the expected SHA-256")
    image = combine(kernel, menu, firmware_volume(uefi))
    with open(args.output, "wb") as file:
        file.write(image)
    print(f"{args.output}: {len(image)} bytes, {len(image) - len(kernel)} more than the kernel")


if __name__ == "__main__":
    main()
