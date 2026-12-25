#!/bin/bash
# Apply the patches in patches/<project path>/ on top of the pinned revisions.
#
# Can be repeated: every project is reset to its pinned revision first. It refuses to
# do that when a project has uncommitted changes.
#
# Usage: apply-patches.sh [source root]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
enter_tree "${1:-.}"

mapfile -t projects < <(cd "$BASALT_DIR/patches" && find . -name '*.patch' -printf '%h\n' | sort -u | cut -c3-)

for project in "${projects[@]}"; do
    [[ -z $(git -C "$project" status --porcelain) ]] || die "$project has uncommitted changes"
done

for project in "${projects[@]}"; do
    base=$(repo forall "$project" -c 'echo $REPO_LREV')
    git -C "$project" checkout --quiet -B basalt "$base"
    # Fixed committer data gives the same commit IDs on every computer. The kernel version
    # contains the commit ID.
    GIT_COMMITTER_NAME=Basalt GIT_COMMITTER_EMAIL=basalt@invalid \
        git -C "$project" -c commit.gpgSign=false am --quiet --keep-cr --committer-date-is-author-date \
        "$BASALT_DIR/patches/$project"/*.patch
    echo "$project: $(ls "$BASALT_DIR/patches/$project" | wc -l) patches"
done

git -C vendor/xiaomi/sm8150-common checkout --quiet -- sm8150-common-vendor.mk
python3 "$BASALT_DIR/tools/trim_vendor.py" device/xiaomi/sm8150-common \
    vendor/xiaomi/sm8150-common vendor/xiaomi/nabu
