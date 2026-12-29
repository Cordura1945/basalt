#!/bin/bash
# Create the signing keys in keys/nabu.
#
# Everybody who has these keys can sign updates for your tablet. Without them you can't
# update it without wiping it. Keep an encrypted backup offline and never upload them.
#
# Usage: generate-keys.sh [source root]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
enter_tree "${1:-.}"
# shellcheck disable=SC1091
source script/common.sh

readonly KEYS=$ROOT/keys/$DEVICE
[[ ! -e $KEYS/avb.pem ]] || die "$KEYS already contains keys"

read -rp "Key passphrase: " -s password
echo
[[ -n $password ]] || die "the passphrase can't be empty"
read -rp "Repeat it: " -s repeated
echo
[[ $password == "$repeated" ]] || die "the passphrases are different"

# Unencrypted keys only exist in RAM.
tmp=$(mktemp -d /dev/shm/basalt-keys.XXXXXXXXXX)
trap 'rm -rf "$tmp"' EXIT

export PATH=$ROOT/prebuilts/build-tools/linux-x86/bin:$PATH
(
    cd "$tmp"
    # shellcheck disable=SC2154
    for key in "${signing_keys[@]}"; do
        # make_key returns 1 on success
        "$ROOT/development/tools/make_key" "$key" "/CN=BasaltOS/" < /dev/null || true
        [[ -s $key.pk8 && -s $key.x509.pem ]] || die "$key was not created"
    done
    openssl genrsa 4096 | openssl pkcs8 -topk8 -nocrypt -out avb.pem
    "$ROOT/external/avb/avbtool.py" extract_public_key --key avb.pem --output avb_pkmd.bin
)
# The assignments take effect from left to right, new_password has to come first.
# shellcheck disable=SC2097,SC2098
new_password=$password password="" "$ROOT/script/encrypt-keys" "$tmp"

mkdir -p "$KEYS"
chmod 700 "$KEYS"
cp "$tmp"/* "$KEYS/"
echo "Created $(ls "$tmp" | wc -l) files in $KEYS"
