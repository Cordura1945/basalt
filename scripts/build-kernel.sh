#!/bin/bash
# Build the kernel, the device trees and the kernel headers from source.
#
# Writes Image, dtb/, dtbo.img and headers/ to device/basalt/nabu-kernel/ in the source tree.
# The result only depends on the sources and on the module signing key. The key is created
# once and kept in keys/, a new one would change the Image. Nothing is done when the result is
# already there.
#
# Usage: build-kernel.sh [source root]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
enter_tree "${1:-.}"

SRC=$(realpath "$ROOT/kernel/xiaomi/sm8150")
readonly SRC
readonly OUT=$ROOT/out/basalt-kernel
readonly DEST=$ROOT/device/basalt/nabu-kernel
readonly KEY=$ROOT/keys/$DEVICE-kernel-modules.pem
readonly NEW=$OUT/result
readonly STAMP=$OUT/basalt-inputs

export PATH=$ROOT/prebuilts/clang/kernel/linux-x86/clang-r416183b/bin:$PATH
export KBUILD_BUILD_USER=basalt KBUILD_BUILD_HOST=basalt KBUILD_BUILD_VERSION=1
KBUILD_BUILD_TIMESTAMP=$(TZ=UTC git -C "$SRC" log -1 --date=format-local:'%a %b %d %H:%M:%S UTC %Y' --format=%cd)
export KBUILD_BUILD_TIMESTAMP LC_ALL=C TZ=UTC

kmake() {
    # KCPPFLAGS keeps the directory of the source tree out of the Image.
    make -C "$SRC" O="$OUT" KCPPFLAGS="-fmacro-prefix-map=$SRC/=" ARCH=arm64 LLVM=1 LLVM_IAS=1 LD=ld.lld \
        CROSS_COMPILE=aarch64-linux-gnu- CLANG_TRIPLE=aarch64-linux-gnu- \
        CROSS_COMPILE_COMPAT=arm-linux-gnueabi- CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
        DTC_EXT="$(command -v dtc)" -j"$(nproc)" "$@"
}

if [[ ! -f $KEY ]]; then
    mkdir -p "$(dirname "$KEY")"
    (umask 077 && openssl req -new -nodes -utf8 -sha512 -days 36500 -batch -x509 \
        -newkey rsa:4096 -subj "/CN=Basalt kernel modules/" \
        -addext "keyUsage=digitalSignature" -outform PEM -out "$KEY" -keyout "$KEY.tmp" 2> /dev/null
    cat "$KEY.tmp" >> "$KEY"
    rm "$KEY.tmp")
fi

# Empty when the kernel source has changes that aren't committed, then it is always built.
inputs=
[[ -n $(git -C "$SRC" status --porcelain) ]] || inputs=$({
    git -C "$SRC" rev-parse HEAD
    git -C "$ROOT/prebuilts/clang/kernel/linux-x86/clang-r416183b" rev-parse HEAD
    cat "$KEY" "$BASALT_DIR/scripts/build-kernel.sh" "$BASALT_DIR/scripts/lib.sh"
} | sha256sum)
if [[ -n $inputs && $(cat "$STAMP" 2> /dev/null) == "$inputs" && -d $DEST/headers/usr ]] &&
    (cd "$DEST" && sha256sum --check --quiet SHA256SUMS); then
    echo "the kernel is up to date"
    exit 0
fi
rm -f "$STAMP"

mkdir -p "$OUT/certs"
kmake "${KERNEL_CONFIGS[@]}"
python3 "$BASALT_DIR/tests/check_kernel_config.py" "$OUT/.config" \
    "$ROOT/kernel/configs/t/android-4.14" \
    "$SRC/arch/arm64/configs/vendor/xiaomi/basalt-hardening.config"

# The kernel makefile creates a new key when x509.genkey is newer than the key.
touch -d @0 "$OUT/certs/x509.genkey"
cmp --silent "$KEY" "$OUT/certs/signing_key.pem" ||
    (umask 077 && cp "$KEY" "$OUT/certs/signing_key.pem")
kmake Image dtbs

rm -rf "$NEW"
mkdir -p "$NEW/dtb" "$NEW/headers"
kmake INSTALL_HDR_PATH="$NEW/headers/usr" headers_install > "$OUT/headers.log"
find "$NEW/headers" \( -name .install -o -name ..install.cmd \) -delete
# bionic has its own versions of a few names in these files. Change them like
# bionic/libc/kernel/tools/clean_header.py does, LineageOS runs that on the same files.
sed -i -E -e 's/\bsigaction\b/__kernel_sigaction/g' -e 's/\b_NSIG\b/_KERNEL__NSIG/g' \
    -e 's/\bSIGRT(MIN|MAX)\b/__SIGRT\1/g' -e 's/\bsize_t\b/__kernel_size_t/' "$NEW/headers/usr/include/asm-generic/signal.h"
sed -i 's|^#include <linux/types.h>$|#include <bits/epoll_event.h>\n&|' "$NEW/headers/usr/include/linux/eventpoll.h"
for name in 'struct __kernel_sigaction' '#define _KERNEL__NSIG' '#include <bits/epoll_event.h>'; do
    grep -q "^$name" "$NEW/headers/usr/include/"{asm-generic/signal,linux/eventpoll}.h ||
        die "the kernel headers changed, update build-kernel.sh"
done

readonly DTS=$OUT/arch/arm64/boot/dts/qcom
readonly OVERLAY=$DTS/nabu-sm8150-overlay.dtbo
for dtb in "$DTS"/sm8150*-xiaomi.dtb; do
    fdtoverlay -i "$dtb" -o "$OUT/overlay-test.dtb" "$OVERLAY" ||
        die "the nabu overlay doesn't apply to $(basename "$dtb")"
    cp "$dtb" "$NEW/dtb/"
done
python3 "$ROOT/system/libufdt/utils/src/mkdtboimg.py" create "$NEW/dtbo.img" \
    --page_size=4096 "$OVERLAY"
cp "$OUT/arch/arm64/boot/Image" "$NEW/Image"
(cd "$NEW" && sha256sum Image dtb/*.dtb dtbo.img | tee SHA256SUMS)

# Files that stay the same keep their time, so that the ROM build doesn't use them again.
mkdir -p "$DEST"
rsync --recursive --links --checksum --delete "$NEW/dtb" "$NEW/headers" "$NEW/dtbo.img" "$NEW/Image" \
    "$NEW/SHA256SUMS" "$DEST/"
[[ -z $inputs ]] || echo "$inputs" > "$STAMP"
