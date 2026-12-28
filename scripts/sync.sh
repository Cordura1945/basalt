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
    repo sync --current-branch --no-tags "$@"
    echo "$state" > .repo/basalt-synced
fi

mkdir -p device/basalt
for dir in nabu nabu-kernel; do
    rsync --archive --checksum --no-times --exclude=/Image --exclude=/dtb --exclude=/dtbo.img --exclude=/headers --exclude=/SHA256SUMS --exclude=.gitignore \
        "$BASALT_DIR/device/basalt/$dir/" "device/basalt/$dir/"
done

"$BASALT_DIR/scripts/apply-patches.sh" .
