#!/bin/bash
# Sign a finished build and check the result.
#
# Uses the signing steps of GrapheneOS' script/generate-release.sh. The rest of that script
# creates factory images for Pixels and is not used, it would flash a bootloader.
#
# Usage: release.sh <build number> [source root]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
[[ $# -ge 1 ]] || die "usage: release.sh <build number> [source root]"
build=$1
enter_tree "${2:-.}"
lock_tree

grep -qx VARIANT=user "releases/$build/build-info.txt" ||
    echo "warning: this is not a user build, don't use it every day" >&2

"$BASALT_DIR/tools/check_target_files.py" "releases/$build/$DEVICE-target_files.zip" "$build"

readonly MARKER="source device/common/generate-factory-images-common.sh"
[[ $(grep -cxF "$MARKER" script/generate-release.sh) -eq 1 ]] ||
    die "script/generate-release.sh changed, update release.sh"
sign_script=script/.basalt-sign.sh
public=releases/$build/publish
# The earlier result is in publish.old while the new one takes its place.
restore() { [[ -e $public || ! -e $public.old ]] || mv "$public.old" "$public"; }
cleanup() {
    cd "$ROOT"
    rm -f "$sign_script"
    restore
    rm -rf "$public.new"
}
restore
trap cleanup EXIT
sed "/^${MARKER//\//\\/}\$/,\$d" script/generate-release.sh > "$sign_script"
bash "$sign_script" "$DEVICE" "$build"

out=releases/$build/release-$DEVICE-$build
# An earlier result stays until the new one has passed all checks.
rm -rf "$public.new"
mkdir "$public.new"
cp "$out/$DEVICE-img-$build.zip" "$out/$DEVICE-ota_update-$build.zip" "$public.new/"
cp "$out/$DEVICE"-{alpha,beta,stable,testing} "$public.new/"
cp "keys/$DEVICE/avb_pkmd.bin" "$public.new/"
cp "releases/$build/build-info.txt" "releases/$build/manifest.xml" "$public.new/"

"$BASALT_DIR/tests/verify_release.py" --avbtool external/avb/avbtool.py \
    --avb-key "keys/$DEVICE/avb_pkmd.bin" "$public.new/$DEVICE-img-$build.zip"

(cd "$public.new" && sha256sum -- * > SHA256SUMS)
rm -rf "$public.old"
[[ ! -e $public ]] || mv "$public" "$public.old"
mv "$public.new" "$public"
rm -rf "$public.old"
echo "Finished: $public"
