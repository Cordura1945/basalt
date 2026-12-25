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

grep -qx VARIANT=user "releases/$build/build-info.txt" ||
    echo "warning: this is not a user build, don't use it every day" >&2

readonly MARKER="source device/common/generate-factory-images-common.sh"
[[ $(grep -cxF "$MARKER" script/generate-release.sh) -eq 1 ]] ||
    die "script/generate-release.sh changed, update release.sh"
sign_script=script/.basalt-sign.sh
trap 'rm -f "$ROOT/$sign_script"' EXIT
sed "/^${MARKER//\//\\/}\$/,\$d" script/generate-release.sh > "$sign_script"
bash "$sign_script" "$DEVICE" "$build"

out=releases/$build/release-$DEVICE-$build
public=releases/$build/publish
rm -rf "$public"
mkdir "$public"
cp "$out/$DEVICE-img-$build.zip" "$out/$DEVICE-ota_update-$build.zip" "$public/"
cp "$out/$DEVICE"-{alpha,beta,stable,testing} "$public/"
cp "keys/$DEVICE/avb_pkmd.bin" "$public/"
cp "releases/$build/build-info.txt" "releases/$build/manifest.xml" "$public/"

"$BASALT_DIR/tests/verify_release.py" --avbtool external/avb/avbtool.py \
    --avb-key "keys/$DEVICE/avb_pkmd.bin" "$public/$DEVICE-img-$build.zip"

(cd "$public" && sha256sum -- * > SHA256SUMS)
echo "Finished: $public"
