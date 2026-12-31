#!/bin/bash
# Build the ROM. Run build-kernel.sh first.
#
# Usage: build.sh [source root] [user|userdebug]
#
# The build number is the date and the first free number from 00 to 99. Set BUILD_NUMBER to repeat
# an earlier build, e.g. BUILD_NUMBER=2026122500. Its old result has to be moved away first.
# Set BASALT_BOOTMENU=true for a ROM with the start menu for Windows (build-bootmenu.sh first).
# Set KEEP_GOING=1 to continue after an error and see more errors in one run.

set -o errexit -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
enter_tree "${1:-.}"
variant=${2:-user}
lock_tree
[[ $variant == user || $variant == userdebug ]] || die "unknown variant $variant"

(cd device/basalt/nabu-kernel && sha256sum --check --quiet SHA256SUMS) ||
    die "the kernel is missing or was changed, run scripts/build-kernel.sh"

if [[ ${BASALT_BOOTMENU:-} == true ]]; then
    (cd device/basalt/nabu-kernel && sha256sum --check --quiet Image.bootmenu.SHA256SUMS) ||
        die "the boot menu is missing or older than the kernel, run scripts/build-bootmenu.sh"
fi
export BASALT_BOOTMENU=${BASALT_BOOTMENU:-false}

if [[ -z ${BUILD_NUMBER:-} ]]; then
    today=$(date -u +%Y%m%d)
    for number in {00..99}; do
        BUILD_NUMBER=$today$number
        [[ -e releases/$BUILD_NUMBER ]] || break
    done
fi
[[ $BUILD_NUMBER =~ ^[0-9]{10}$ ]] || die "the build number needs 10 digits, for example 2026122500"
[[ ! -e releases/$BUILD_NUMBER ]] || die "releases/$BUILD_NUMBER already exists, move it away first"
export BUILD_NUMBER
BUILD_DATETIME=${BUILD_DATETIME:-$(date -u +%s)}
export BUILD_DATETIME BUILD_USERNAME=basalt BUILD_HOSTNAME=basalt
# Without this the Updater app isn't built and nothing contacts the GrapheneOS update server.
unset OFFICIAL_BUILD

# shellcheck disable=SC1091
source build/envsetup.sh
lunch nabu cur "$variant" 9>&-
# Android doesn't rebuild a file only because the build number changed. In an output directory that was
# used before, some partitions would keep the number and the fingerprint of the earlier build.
if [[ -d out ]]; then
    m installclean 9>&-
    [[ ! -d out/soong/.intermediates ]] ||
        find out/soong/.intermediates -type f -name '*build*.prop' -delete
fi
rm -f releases/last-build
m ${KEEP_GOING:+-k} target-files-package otatools-package 9>&-
script/finalize.sh

release=releases/$BUILD_NUMBER
{
    echo "BUILD_NUMBER=$BUILD_NUMBER"
    echo "BUILD_DATETIME=$BUILD_DATETIME"
    echo "VARIANT=$variant"
    echo "BASALT_BOOTMENU=$BASALT_BOOTMENU"
    echo "BASALT_COMMIT=$(git -C "$BASALT_DIR" rev-parse HEAD)"
} > "$release/build-info.txt"
"$BASALT_DIR/tools/check_target_files.py" "$release" "$variant"
repo manifest --revision-as-HEAD > "$release/manifest.xml.new"
mv "$release/manifest.xml.new" "$release/manifest.xml"
# For the upload. An older build can have a higher number.
echo "$BUILD_NUMBER" > releases/last-build
echo "Unsigned build in $release. Continue with scripts/release.sh $BUILD_NUMBER"
