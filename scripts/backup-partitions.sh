#!/bin/bash
# Save the partitions of the tablet before anything is installed. Only reads from the tablet.
#
# Needs the recovery of a userdebug build and "adb root". userdata and super are left out:
# userdata is encrypted and super is part of every system image.
# The copies contain keys and serial numbers of your tablet, never upload them.
#
# Usage: backup-partitions.sh <new directory>

set -o errexit -o nounset -o pipefail

[[ $# -eq 1 && ! -e $1 ]] || { echo "usage: backup-partitions.sh <new directory>" >&2; exit 1; }
umask 077
mkdir -p "$1"
cd "$1"

adb root > /dev/null
adb wait-for-recovery
[[ $(adb shell id -u | tr -d '\r') == 0 ]] || { echo "error: no root in recovery" >&2; exit 1; }

save() { # <name> <shell command that writes the data to stdout>
    local expected actual
    # exec-out doesn't change the data like adb shell can do
    adb exec-out "$2" > "$1"
    expected=$(adb shell "$2 | sha256sum" | cut -d' ' -f1)
    actual=$(sha256sum "$1" | cut -d' ' -f1)
    [[ $expected == "$actual" ]] || { echo "error: $1 was not copied correctly" >&2; exit 1; }
    echo "$actual  $1" >> SHA256SUMS
    echo "saved $1 ($(stat -c %s "$1") bytes)"
}

adb shell 'ls -l /dev/block/by-name/' | tr -d '\r' > partitions.txt
adb shell 'cat /proc/partitions' | tr -d '\r' > proc-partitions.txt

# Partition tables: the first 6 and the last 5 blocks of 4096 bytes of every disk
for disk in $(adb shell 'ls /sys/block' | tr -d '\r' | grep -x 'sd[a-z]'); do
    blocks=$(($(adb shell "cat /sys/block/$disk/size" | tr -d '\r') / 8))
    save "gpt-main-$disk.img" "dd if=/dev/block/$disk bs=4096 count=6 2>/dev/null"
    save "gpt-backup-$disk.img" "dd if=/dev/block/$disk bs=4096 skip=$((blocks - 5)) 2>/dev/null"
done

for name in $(adb shell 'ls /dev/block/by-name/' | tr -d '\r'); do
    case $name in
        userdata | super | sd[a-z] | mmcblk* | loop* | dm-* | zram*) continue ;;
    esac
    save "$name.img" "dd if=/dev/block/by-name/$name bs=1048576 2>/dev/null"
done
echo "Finished. Copy this directory to a second, encrypted medium."
