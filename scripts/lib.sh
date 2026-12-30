# shellcheck shell=bash disable=SC2034
# Shared settings, sourced by all scripts.

readonly DEVICE=nabu
# The emulator of AOSP that is closest to the tablet: large screen, no mobile network.
readonly EMULATOR_PRODUCT=sdk_tablet_x86_64 EMULATOR_DEVICE=emu64x
# In the source tree, because some modules refuse an output directory outside of it.
readonly EMULATOR_OUT=out_emulator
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

# Only one build at a time in a source tree. The lock ends with the script, also after a crash.
# Programs that keep running in the background must not inherit it: start them with 9>&-.
lock_tree() {
    exec 9> "$ROOT/.repo/basalt.lock"
    flock --nonblock 9 || die "build.sh or release.sh is already running in $ROOT"
}

# The scripts run in the root of the source tree.
enter_tree() {
    ROOT=$(realpath "${1:-.}")
    [[ -d $ROOT/.repo && -f $ROOT/script/generate-release.sh ]] ||
        die "$ROOT is not a synced source tree, run scripts/sync.sh first"
    cd "$ROOT" || exit
}
