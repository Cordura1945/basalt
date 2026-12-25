#!/bin/bash
# Run the key storage code of vold on an ext4 image like /metadata, with a fake Keymaster that
# ignores requests to delete keys. Checks that overwriteKey() removes the key from the block
# device. Needs root for the loop device, Clang, OpenSSL headers and e2fsprogs.
#
# This doesn't test the UFS storage, the Keymaster or SELinux rules of the tablet.
#
# Usage: run_vold_test.sh <system/vold with the patches applied>

set -o errexit -o nounset -o pipefail

vold=$(realpath "$1")
here=$(realpath "$(dirname "${BASH_SOURCE[0]}")")
[[ $EUID -eq 0 ]] || { echo "error: needs root to mount an image" >&2; exit 1; }

work=$(mktemp -d)
cleanup() {
    mountpoint --quiet "$work/mnt" && umount "$work/mnt"
    [[ -z ${loop:-} ]] || losetup --detach "$loop"
    rm -rf "$work"
}
trap cleanup EXIT

# Quoted includes prefer the directory of the source file, so the fakes have to be next to it.
cp -r "$here/fakes" "$work/src"
cp "$here/vold_test.cpp" "$vold"/{KeyStorage,FileDeviceUtils}.{cpp,h} "$vold"/KeyBuffer.{cpp,h} \
    "$vold/secdiscard.cpp" "$work/src"
cd "$work/src"
flags=(-std=gnu++20 -O1 -Wall -Wno-deprecated-declarations -Werror=return-type -I. -Dmemset_explicit=memset
    -include sys/ioctl.h)
"${CXX:-clang++}" "${flags[@]}" vold_test.cpp KeyStorage.cpp KeyBuffer.cpp -o "$work/vold_test" -lcrypto
"${CXX:-clang++}" "${flags[@]}" secdiscard.cpp FileDeviceUtils.cpp -o "$work/secdiscard"

# Same features as Android's mke2fs.conf where the kernel and mke2fs know them.
truncate --size=16M "$work/metadata.img"
mke2fs -q -t ext4 -b 4096 -O ^inline_data "$work/metadata.img"
loop=$(losetup --find --show "$work/metadata.img")
mkdir "$work/mnt"
mount -t ext4 -o noatime,nosuid,nodev,discard "$loop" "$work/mnt"
"$work/vold_test" "$loop" "$work/mnt" "$work/secdiscard"
