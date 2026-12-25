#!/bin/bash
# Evaluate the product and board configuration of nabu with ckati, without a build.
#
# Works on a synced tree, or on a partial tree when ckati and release-config are provided
# through CKATI and RELEASE_CONFIG.
#
# Usage: check_product_config.sh <source root> [user|userdebug] [variable...]

set -o errexit -o nounset -o pipefail

cd "$1"
variant=${2:-user}
shift $(($# > 1 ? 2 : 1))
vars=("$@")
[[ ${#vars[@]} -gt 0 ]] || vars=(TARGET_DEVICE PLATFORM_VERSION PLATFORM_SECURITY_PATCH BOARD_AVB_ENABLE)

ckati=${CKATI:-prebuilts/build-tools/linux-x86/bin/ckati}
export OUT_DIR=${OUT_DIR:-out}
if [[ -n ${RELEASE_CONFIG:-} ]]; then
    mkdir -p "$OUT_DIR"
    cp "$RELEASE_CONFIG" "$OUT_DIR/release-config"
fi

export TARGET_PRODUCT=nabu TARGET_RELEASE=cur TARGET_BUILD_VARIANT=$variant
export TARGET_BUILD_APPS="" TARGET_BUILD_UNBUNDLED="" CALLED_FROM_SETUP=true BUILD_SYSTEM=build/make/core
mkdir -p "$OUT_DIR/.module_paths"
if [[ ! -s $OUT_DIR/.module_paths/AndroidProducts.mk.list ]]; then
    printf '%s\n' device/basalt/nabu/AndroidProducts.mk > "$OUT_DIR/.module_paths/AndroidProducts.mk.list"
fi
date +%s > "$OUT_DIR/build_date.txt"
export BUILD_DATETIME_FILE=$OUT_DIR/build_date.txt
export DUMP_MANY_VARS="${vars[*]}"
exec "$ckati" -f build/make/core/config.mk --no_builtin_rules --werror_find_emulator dump-many-vars
