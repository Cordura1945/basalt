#!/bin/bash
# Build the ROM. Run build-kernel.sh first.
#
# Usage: build.sh [source root] [user|userdebug]
#
# Set BUILD_NUMBER to repeat an earlier build, e.g. BUILD_NUMBER=2026122500.
# Set BASALT_BOOTMENU=true for a ROM with the start menu for Windows (build-bootmenu.sh first).
# Set KEEP_GOING=1 to continue after an error and see more errors in one run.

set -o errexit -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
enter_tree "${1:-.}"
variant=${2:-user}
[[ $variant == user || $variant == userdebug ]] || die "unknown variant $variant"

(cd device/basalt/nabu-kernel && sha256sum --check --quiet SHA256SUMS) ||
    die "the kernel is missing or was changed, run scripts/build-kernel.sh"

if [[ ${BASALT_BOOTMENU:-} == true ]]; then
    (cd device/basalt/nabu-kernel && sha256sum --check --quiet Image.bootmenu.SHA256SUMS) ||
        die "the boot menu is missing or older than the kernel, run scripts/build-bootmenu.sh"
fi
export BASALT_BOOTMENU=${BASALT_BOOTMENU:-false}

export BUILD_NUMBER=${BUILD_NUMBER:-$(date -u +%Y%m%d)00}
BUILD_DATETIME=${BUILD_DATETIME:-$(date -u +%s)}
export BUILD_DATETIME BUILD_USERNAME=basalt BUILD_HOSTNAME=basalt
# Without this the Updater app isn't built and nothing contacts the GrapheneOS update server.
unset OFFICIAL_BUILD

# shellcheck disable=SC1091
source build/envsetup.sh
lunch nabu cur "$variant"
m ${KEEP_GOING:+-k} target-files-package otatools-package
script/finalize.sh

release=releases/$BUILD_NUMBER
{
    echo "BUILD_NUMBER=$BUILD_NUMBER"
    echo "BUILD_DATETIME=$BUILD_DATETIME"
    echo "VARIANT=$variant"
    echo "BASALT_BOOTMENU=$BASALT_BOOTMENU"
    echo "BASALT_COMMIT=$(git -C "$BASALT_DIR" rev-parse HEAD)"
} > "$release/build-info.txt"
repo manifest --revision-as-HEAD > "$release/manifest.xml"
echo "Unsigned build in $release. Continue with scripts/release.sh $BUILD_NUMBER"
