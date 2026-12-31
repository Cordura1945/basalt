#!/bin/bash
# Download the pinned sources.
#
# The manifest of the GrapheneOS release is checked against the commit in lib.sh and
# against the signature of the tag. The public key is downloaded from grapheneos.org, compare
# it with a second source before you trust it.
#
# Can be repeated after a change in this repository. Files that stay the same keep their time,
# so that the next build only repeats what is affected.
#
# Usage: sync.sh <directory> [arguments for repo sync, e.g. -j8]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Remove what an interrupted "repo sync" leaves behind. "repo" itself does not notice these:
# - Git refuses to work with old lock files.
# - A repository without any result has to be created again, because clone-depth is only used for
#   new ones. The complete history of the prebuilt tools would be downloaded otherwise.
# - Files are missing when writing them was interrupted (index.lock or no index), and it refuses to
#   continue when applying a patch was interrupted (rebase-apply).
clean_interrupted() {
    local dir path
    [[ -d .repo/projects ]] || return 0
    while IFS= read -r dir; do
        path=${dir#.repo/projects/}
        path=${path%.git}
        if [[ $(cat "$dir/HEAD" 2> /dev/null) == [0-9a-f]* ]]; then
            [[ -e $dir/index.lock || ! -e $dir/index || -d $dir/rebase-apply ]] || continue
            echo "incomplete, writing the files again: $path"
            rm -rf "$dir"/*.lock "$dir/rebase-apply"
            mkdir -p "$path"
            git --git-dir="$dir" --work-tree="$path" reset --quiet --hard
            continue
        elif [[ -e $dir/shallow || -e $dir/packed-refs ||
            -n $(find "$dir/refs" -type f ! -name '*.lock' -print -quit 2> /dev/null) ]]; then
            continue
        fi
        echo "incomplete, starting again: $path"
        rm -rf "$dir"
    done < <(find .repo/projects -type d -name '*.git' -prune)
    find .repo/projects .repo/project-objects -type f \( -name '*.lock' -o -name 'tmp_pack_*' \) -delete
}

[[ $# -ge 1 ]] || die "usage: sync.sh <directory> [repo sync arguments]"
mkdir -p "$1"
cd "$1"
shift

repo init -u https://github.com/GrapheneOS/platform_manifest.git \
    -b "refs/tags/$GRAPHENEOS_TAG" --git-lfs

signers=$PWD/.repo/grapheneos_allowed_signers
[[ -s $signers ]] || curl --fail --silent --show-error \
    https://grapheneos.org/allowed_signers -o "$signers"
git -C .repo/manifests config gpg.ssh.allowedSignersFile "$signers"
git -C .repo/manifests verify-tag "$GRAPHENEOS_TAG"
commit=$(git -C .repo/manifests rev-parse "$GRAPHENEOS_TAG^{commit}")
[[ $commit == "$GRAPHENEOS_MANIFEST_COMMIT" ]] ||
    die "tag $GRAPHENEOS_TAG points to $commit instead of $GRAPHENEOS_MANIFEST_COMMIT"

mkdir -p .repo/local_manifests
cp "$BASALT_DIR/manifests/basalt.xml" .repo/local_manifests/basalt.xml

# "repo sync" would remove the patches and so change the time of every patched file.
state=$({ echo "$GRAPHENEOS_MANIFEST_COMMIT"; cat .repo/local_manifests/basalt.xml; } | sha256sum)
if [[ $(cat .repo/basalt-synced 2> /dev/null) != "$state" ]]; then
    rm -f .repo/basalt-synced
    clean_interrupted
    repo sync --current-branch --no-tags "$@"
    echo "$state" > .repo/basalt-synced
fi

mkdir -p device/basalt
for dir in apps look note weather nabu nabu-kernel; do
    rsync --archive --checksum --no-times --exclude=/Image --exclude=/dtb --exclude=/dtbo.img --exclude=/headers --exclude=/SHA256SUMS --exclude=.gitignore \
        "$BASALT_DIR/device/basalt/$dir/" "device/basalt/$dir/"
done

"$BASALT_DIR/scripts/fetch-apps.sh" device/basalt/apps/prebuilt
"$BASALT_DIR/scripts/apply-patches.sh" .
