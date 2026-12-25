# shellcheck shell=bash disable=SC2034
# Shared settings, sourced by all scripts.

readonly DEVICE=nabu
readonly GRAPHENEOS_TAG=2026121600
# Commit the tag points to. The manifest in it pins every project to a commit.
readonly GRAPHENEOS_MANIFEST_COMMIT=b8bb8e751c76ff8cf8b99a8b5162a323df32327c
readonly KERNEL_CONFIGS=(
    vendor/sm8150-perf_defconfig
    vendor/xiaomi/sm8150-common.config
    vendor/xiaomi/nabu.config
    vendor/xiaomi/basalt-hardening.config
)

BASALT_DIR=$(realpath "$(dirname "${BASH_SOURCE[0]}")/..")
readonly BASALT_DIR

die() {
    echo "error: $*" >&2
    exit 1
}

# The scripts run in the root of the source tree.
enter_tree() {
    ROOT=$(realpath "${1:-.}")
    [[ -d $ROOT/.repo && -f $ROOT/script/generate-release.sh ]] ||
        die "$ROOT is not a synced source tree, run scripts/sync.sh first"
    cd "$ROOT" || exit
}
