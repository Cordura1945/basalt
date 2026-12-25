#!/bin/bash
# Export the commits on the "basalt" branches of a source tree as patches.
#
# Usage: export_patches.sh <source root> <project path>...

set -o errexit -o nounset -o pipefail

root=$(realpath "$1")
shift
patches=$(realpath "$(dirname "${BASH_SOURCE[0]}")/../patches")

for path in "$@"; do
    base=$(git -C "$root/$path" merge-base basalt "${BASE:-m/basalt}")
    rm -rf "${patches:?}/$path"
    mkdir -p "$patches/$path"
    git -C "$root/$path" format-patch --quiet --zero-commit --no-signature --no-renames \
        --output-directory "$patches/$path" "$base..basalt"
    echo "$path: $(ls "$patches/$path" | wc -l) patches on ${base:0:12}"
done
