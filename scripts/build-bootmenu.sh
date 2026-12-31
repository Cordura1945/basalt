#!/bin/bash
# Build the start menu (Basalt or Windows) and add it to the kernel. Run build-kernel.sh first,
# then BASALT_BOOTMENU=true build.sh. Without this script the ROM has no menu and no UEFI.
#
# The UEFI contains drivers of Qualcomm and Xiaomi without source code. It is downloaded in a fixed
# version and never becomes part of this repository.
#
# Usage: build-bootmenu.sh [source root]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
enter_tree "${1:-.}"

readonly UEFI_VERSION=2611.21
readonly UEFI_URL=https://github.com/remtrik-stuff/MiPad5-Windows-Releases/releases/download/$UEFI_VERSION/XiaomiPad5.UEFI-v$UEFI_VERSION.img
readonly UEFI_SHA256=bad34edf94e5c44da3bdd7d700a9287b99ddd10e8b7def8bacd072409140fd42
readonly DEST=$ROOT/device/basalt/nabu-kernel
readonly OUT=$ROOT/out/basalt-bootmenu

(cd "$DEST" && sha256sum --check --quiet SHA256SUMS) ||
    die "the kernel is missing or was changed, run scripts/build-kernel.sh"

mkdir -p "$OUT"
uefi=$OUT/uefi-$UEFI_VERSION.img
if ! sha256sum --check --status <<< "$UEFI_SHA256  $uefi"; then
    curl --fail --silent --show-error --location --output "$uefi" "$UEFI_URL"
fi
make -C "$BASALT_DIR/bootmenu" OUT="$OUT" LLVM="$ROOT/prebuilts/clang/kernel/linux-x86/clang-r416183b/bin/"
"$BASALT_DIR/tools/add_bootmenu.py" --kernel "$DEST/Image" --menu "$OUT/bootmenu.bin" \
    --uefi "$uefi" --uefi-sha256 "$UEFI_SHA256" --output "$DEST/Image.bootmenu"
# Includes the kernel, so that build.sh notices when only the kernel was built again.
(cd "$DEST" && sha256sum Image Image.bootmenu | tee Image.bootmenu.SHA256SUMS)
