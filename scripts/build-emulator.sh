#!/bin/bash
# Build BasaltOS for the Android emulator, to test the system without the tablet: start, setup, apps,
# settings, boot animation. It has the same system sources and patches as the tablet. The
# kernel, the drivers and everything else from Xiaomi and Qualcomm are not in it.
#
# Usage: build-emulator.sh <source root> <output directory>
#
# The output directory needs about 150 GB. The build for the tablet in out/ isn't touched. Test it with
# test-emulator.sh.

set -o errexit -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
[[ $# -eq 2 ]] || die "usage: build-emulator.sh <source root> <output directory>"
mkdir -p "$2"
OUT_DIR=$(realpath "$2")
export OUT_DIR
enter_tree "$1"
lock_tree
[[ $OUT_DIR != "$ROOT/out" ]] || die "out/ belongs to the build for the tablet"

BUILD_NUMBER=${BUILD_NUMBER:-$(date -u +%Y%m%d)00}
BUILD_DATETIME=${BUILD_DATETIME:-$(date -u +%s)}
export BUILD_NUMBER BUILD_DATETIME BUILD_USERNAME=basalt BUILD_HOSTNAME=basalt
unset OFFICIAL_BUILD

# These are only for the tablet and read settings that the emulator doesn't have. The build system skips
# directories with this file.
readonly TABLET_ONLY=(device/xiaomi vendor/xiaomi vendor/qcom hardware/qcom hardware/qcom-caf hardware/xiaomi
    hardware/lineage hardware/google/pixel)
show_all() {
    local dir
    for dir in "${TABLET_ONLY[@]}"; do rm -f "$dir/.find-ignore"; done
}
trap show_all EXIT
for dir in "${TABLET_ONLY[@]}"; do
    [[ ! -d $dir ]] || touch "$dir/.find-ignore"
done

# shellcheck disable=SC1091
source build/envsetup.sh
lunch "$EMULATOR_PRODUCT" cur userdebug 9>&-
m ${KEEP_GOING:+-k} droid emu_img_zip adb 9>&-

product=$OUT_DIR/target/product/$EMULATOR_DEVICE
result=$OUT_DIR/emulator-$BUILD_NUMBER
rm -rf "$result"
mkdir "$result"
images=("$product"/sdk-repo-linux-system-images*.zip)
[[ -s ${images[0]} && ${#images[@]} -eq 1 ]] || die "no system image in $product"
cp "${images[0]}" "$result/system-images.zip"
{
    echo "BUILD_NUMBER=$BUILD_NUMBER"
    echo "BUILD_DATETIME=$BUILD_DATETIME"
    echo "VARIANT=userdebug"
    echo "PRODUCT=$EMULATOR_PRODUCT"
    echo "BASALT_COMMIT=$(git -C "$BASALT_DIR" rev-parse HEAD)"
} > "$result/build-info.txt"
echo "$result" > "$OUT_DIR/last-emulator"
