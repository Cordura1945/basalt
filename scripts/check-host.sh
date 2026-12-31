#!/bin/bash
# Check whether this computer can build the ROM.
#
# Usage: check-host.sh [directory for the source tree]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

failed=0
check() {
    if "${@:2}"; then
        echo "ok       $1"
    else
        echo "MISSING  $1"
        failed=1
    fi
}

dir=$(realpath "${1:-.}")
memory=$(awk '/^(MemTotal|SwapTotal)/ {sum += $2} END {print int(sum / 1048576)}' /proc/meminfo)
space=$(($(stat -f -c '%a * %S' "$dir") / 1073741824))
threads=$(ulimit -n)
# Most of the space is already used when the sources are there.
needed=400
[[ ! -d $dir/.repo ]] || needed=30
# The output of an earlier build is mostly replaced, a repeated build took less than 5 GiB more.
[[ ! -s $dir/releases/last-build ]] || needed=20
needed=${BASALT_NEEDED_GB:-$needed}

check "Linux on x86_64" test "$(uname -sm)" = "Linux x86_64"
check "at least 60 GiB of RAM and swap together (found $memory)" test "$memory" -ge 60
check "at least $needed GiB free in $dir (found $space)" test "$space" -ge "$needed"
check "open file limit of at least 4096 (found $threads)" test "$threads" -ge 4096
case_test=$(mktemp -d "$dir/.case.XXXXXX")
touch "$case_test/a"
check "case-sensitive file system" test ! -e "$case_test/A"
rm "$case_test/a"
rmdir "$case_test"

for tool in aarch64-linux-gnu-ld arm-linux-gnueabi-as bc bison cpio curl dtc fdtoverlay flex \
        gawk git git-lfs gpg m4 make openssl patch python3 readelf repo rsync ssh-keygen unzip zip; do
    check "$tool" command -v "$tool" > /dev/null
done
check "dtc 1.5 or newer, older versions can't build the overlays" \
    python3 -c "import re, subprocess, sys
v = re.search(r'(\d+)\.(\d+)', subprocess.check_output(['dtc', '--version'], text=True))
sys.exit((int(v[1]), int(v[2])) < (1, 5))"
check "openssl headers for the kernel build" test -f /usr/include/openssl/bio.h

exit $failed
