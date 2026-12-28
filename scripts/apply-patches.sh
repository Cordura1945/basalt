#!/bin/bash
# Apply the patches in patches/<project path>/ on top of the pinned revisions.
#
# Can be repeated: a project whose patches changed is reset to its pinned revision first. It
# refuses to do that when a project has uncommitted changes. Files that stay the same keep
# their time, otherwise the next build would compile everything that uses them again.
#
# Usage: apply-patches.sh [source root]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
enter_tree "${1:-.}"

mapfile -t projects < <(cd "$BASALT_DIR/patches" && find . -name '*.patch' -printf '%h\n' | sort -u | cut -c3-)

for project in "${projects[@]}"; do
    [[ -z $(git -C "$project" status --porcelain) ]] || die "$project has uncommitted changes"
done

times=$(mktemp -d)
trap 'rm -rf "$times"' EXIT
save_times() { # <project> <files>...
    local project=$1 file
    shift
    rm -rf "${times:?}/files"
    for file; do
        [[ -f $project/$file && ! -L $project/$file ]] || continue
        mkdir -p "$times/files/$(dirname "$file")"
        cp --preserve=timestamps "$project/$file" "$times/files/$file"
    done
}
restore_times() { # <project> <files>...
    local project=$1 file
    shift
    for file; do
        ! cmp --silent "$times/files/$file" "$project/$file" ||
            touch --reference="$times/files/$file" "$project/$file"
    done
}

# Projects that had patches the last time and have none now.
patched=.repo/basalt-patched
if [[ -s $patched ]]; then
    while read -r project; do
        echo "$project: patches removed"
        git -C "$project" checkout --quiet --detach "$(repo forall "$project" -c 'echo $REPO_LREV')"
    done < <(comm -23 "$patched" <(printf '%s\n' "${projects[@]}" | sort))
fi
{ cat "$patched" 2> /dev/null || true; printf '%s\n' "${projects[@]}"; } | sort -u > "$patched.new"
mv "$patched.new" "$patched"

for project in "${projects[@]}"; do
    base=$(repo forall "$project" -c 'echo $REPO_LREV')
    stamp=$(git -C "$project" rev-parse --absolute-git-dir)/basalt-patches
    state=$({ echo "$base"; cat "$BASALT_DIR/patches/$project"/*.patch; } | sha256sum)
    if [[ $(cat "$stamp" 2> /dev/null) == "$state $(git -C "$project" rev-parse HEAD)" ]]; then
        echo "$project: unchanged"
        continue
    fi
    mapfile -d '' -t files < <(git -C "$project" diff --name-only -z "$base" HEAD)
    save_times "$project" "${files[@]}"
    git -C "$project" checkout --quiet -B basalt "$base"
    # Fixed committer data gives the same commit IDs on every computer. The kernel version
    # contains the commit ID.
    GIT_COMMITTER_NAME=Basalt GIT_COMMITTER_EMAIL=basalt@invalid \
        git -C "$project" -c commit.gpgSign=false am --quiet --keep-cr --committer-date-is-author-date \
        "$BASALT_DIR/patches/$project"/*.patch
    restore_times "$project" "${files[@]}"
    echo "$state $(git -C "$project" rev-parse HEAD)" > "$stamp"
    echo "$project: $(ls "$BASALT_DIR/patches/$project" | wc -l) patches"
done

printf '%s\n' "${projects[@]}" | sort > "$patched"

save_times vendor/xiaomi/sm8150-common sm8150-common-vendor.mk Android.bp
git -C vendor/xiaomi/sm8150-common checkout --quiet -- sm8150-common-vendor.mk Android.bp
python3 "$BASALT_DIR/tools/trim_vendor.py" device/xiaomi/sm8150-common \
    vendor/xiaomi/sm8150-common vendor/xiaomi/nabu
restore_times vendor/xiaomi/sm8150-common sm8150-common-vendor.mk Android.bp
