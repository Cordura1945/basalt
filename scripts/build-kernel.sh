#!/bin/bash
# Build the kernel, the device trees and the kernel headers from source.
#
# Writes Image, dtb/, dtbo.img and headers/ to device/basalt/nabu-kernel/ in the source tree.
# The result only depends on the sources and on the module signing key. The key is created
# once and kept in keys/, a new one would change the Image.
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

rm -rf "$DEST/dtb" "$DEST/headers"
mkdir -p "$DEST/dtb" "$DEST/headers"
kmake INSTALL_HDR_PATH="$DEST/headers/usr" headers_install > "$OUT/headers.log"
find "$DEST/headers" \( -name .install -o -name ..install.cmd \) -delete

readonly DTS=$OUT/arch/arm64/boot/dts/qcom
readonly OVERLAY=$DTS/nabu-sm8150-overlay.dtbo
for dtb in "$DTS"/sm8150*-xiaomi.dtb; do
    fdtoverlay -i "$dtb" -o "$OUT/overlay-test.dtb" "$OVERLAY" ||
        die "the nabu overlay doesn't apply to $(basename "$dtb")"
    cp "$dtb" "$DEST/dtb/"
done
python3 "$ROOT/system/libufdt/utils/src/mkdtboimg.py" create "$DEST/dtbo.img" \
    --page_size=4096 "$OVERLAY"
cp "$OUT/arch/arm64/boot/Image" "$DEST/Image"

(cd "$DEST" && sha256sum Image dtb/*.dtb dtbo.img | tee SHA256SUMS)
