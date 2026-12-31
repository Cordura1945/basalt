#!/bin/bash
# Download the apps of device/basalt/apps/apps.lock into the source tree.
#
# sync.sh runs it. Every APK has to match the pinned checksum. F-Droid moves old versions to its
# archive, so that is tried as well.
#
# Usage: fetch-apps.sh <directory for the APKs>

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[[ $# -eq 1 ]] || die "usage: fetch-apps.sh <directory>"
readonly LOCK=$BASALT_DIR/device/basalt/apps/apps.lock
readonly SOURCES=(https://f-droid.org/repo https://f-droid.org/archive)
mkdir -p "$1"
cd "$1"

matches() {
    [[ -f $1 ]] && echo "$2  $1" | sha256sum --check --status
}

fetch() {
    local module=$1 file=$2 sha256=$3 source
    matches "$module.apk" "$sha256" && return
    for source in "${SOURCES[@]}"; do
        echo "downloading $file"
        curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
            --retry 5 --max-time 1800 --output "$module.apk.part" "$source/$file" || continue
        if matches "$module.apk.part" "$sha256"; then
            mv "$module.apk.part" "$module.apk"
            return
        fi
        echo "wrong checksum: $source/$file" >&2
    done
    rm -f "$module.apk.part"
    die "could not get $file with the checksum in apps.lock"
}

while read -r module package version sha256 _; do
    [[ -n $module && $module != \#* ]] || continue
    fetch "$module" "${package}_$version.apk" "$sha256"
done < "$LOCK"

# Android.bp installs these libraries next to the APK, see there. Taken from the checked APK again
# each time. Files that stay the same keep their time.
libraries=$(mktemp -d)
trap 'rm -rf "$libraries"' EXIT
for module in BasaltMullvad BasaltSimpleX; do
    mkdir "$libraries/$module"
    unzip -q -j "$module.apk" 'lib/arm64-v8a/*.so' -d "$libraries/$module"
    mkdir -p "$module"
    rsync --recursive --checksum --delete "$libraries/$module/" "$module/"
done
echo "apps are complete"
