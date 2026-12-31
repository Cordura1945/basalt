#!/bin/bash
# Save the partitions of the tablet before anything is installed. Only reads from the tablet.
#
# Needs the recovery of a userdebug build and "adb root". userdata and super are left out:
# userdata is encrypted and super is part of every system image.
# The size of every copy is compared with the size of the partition. The file COMPLETE only exists
# when nothing is missing.
# The copies contain keys and serial numbers of your tablet, never upload them.
#
# Usage: [ADB=<path of adb>] backup-partitions.sh <new directory>

set -o errexit -o nounset -o pipefail

[[ $# -eq 1 && ! -e $1 ]] || { echo "usage: backup-partitions.sh <new directory>" >&2; exit 1; }
ADB=${ADB:-adb}
# The script changes the directory below.
[[ $ADB != */* ]] || ADB=$(realpath "$ADB")
adb() { command "$ADB" "$@"; }
umask 077
mkdir -p "$1"
cd "$1"

# adb root needs a connected tablet and disconnects it for a moment. The result shows in the user id below.
adb wait-for-recovery
adb root > /dev/null || true
adb wait-for-recovery
user=$(adb shell id -u | tr -d '\r') || user=
[[ $user == 0 ]] || { echo "error: no root in recovery" >&2; exit 1; }
device=$(adb shell getprop ro.product.device | tr -d '\r')
[[ $device == nabu ]] || { echo "error: this is no Xiaomi Pad 5 (nabu) but: $device" >&2; exit 1; }

failed=()
save() { # <name> <size in bytes> <shell command that writes the data to stdout>
    local size expected actual code=0
    # exec-out doesn't change the data like adb shell can do. It hides errors of the command on the tablet, but
    # not those of the connection.
    adb exec-out "$3" > "$1.partial" || code=$?
    size=$(stat -c %s "$1.partial")
    expected=$(adb shell "$3 | sha256sum" | cut -d' ' -f1) || expected=
    actual=$(sha256sum "$1.partial" | cut -d' ' -f1)
    # The same read error happens twice, so equal checksums alone prove nothing. The exit code of the pipe is that
    # of sha256sum: when dd fails, only the size shows it.
    if [[ $code -ne 0 || ! $2 =~ ^[1-9][0-9]*$ || $size != "$2" || $expected != "$actual" ]]; then
        echo "error: $1 was not copied correctly ($size of ${2:-unknown} bytes)" >&2
        # Go on, the other partitions are still worth saving.
        failed+=("$1")
        return 0
    fi
    mv "$1.partial" "$1"
    echo "$actual  $1" >> SHA256SUMS
    echo "saved $1 ($size bytes)"
}

adb shell 'ls -l /dev/block/by-name/' | tr -d '\r' > partitions.txt
adb shell 'cat /proc/partitions' | tr -d '\r' > proc-partitions.txt

# Read the lists first: errors inside the head of a for loop are ignored.
disks=$(adb shell 'ls /sys/block' | tr -d '\r' | grep -x 'sd[a-z]') ||
    { echo "error: could not list the disks" >&2; exit 1; }
names=$(adb shell 'ls /dev/block/by-name/' | tr -d '\r') ||
    { echo "error: could not list the partitions" >&2; exit 1; }
# Both lists come from the same directory, a difference means that one of them was cut off.
[[ $(sort <<< "$names") == "$(sed -nE 's/^(.* )?([^ ]+) -> .*/\2/p' partitions.txt | sort)" ]] ||
    { echo "error: two lists of the partitions differ, start again" >&2; exit 1; }
# Contains the calibration of this tablet and exists nowhere else.
grep -qx persist <<< "$names" || { echo "error: the list has no partition persist" >&2; exit 1; }

# The kernel has its own list, it doesn't depend on the names. Size in blocks of 1024 bytes.
kernel=$(awk '$4 ~ /^sd[a-z][0-9]*$/ && $3 ~ /^[0-9]+$/ {print $4, $3}' proc-partitions.txt | sort)
[[ $(sort <<< "$disks") == "$(sed -nE 's/^(sd[a-z]) .*/\1/p' <<< "$kernel")" ]] ||
    { echo "error: two lists of the disks differ, start again" >&2; exit 1; }
linked=$(sed -nE 's/.* -> (.*\/)?(sd[a-z][0-9]+)$/\2/p' partitions.txt | sort -u)
nodes=$(sed -nE 's/^(sd[a-z][0-9]+) .*/\1/p' <<< "$kernel" | sort -u)
[[ -z $(comm -23 <(echo "$linked") <(echo "$nodes")) ]] ||
    { echo "error: the lists of the disks and the partitions don't match, start again" >&2; exit 1; }
# Several disks can use the same name, then only one of these partitions has a link.
unnamed=$(comm -13 <(echo "$linked") <(echo "$nodes"))
kilobytes() { sed -n "s/^$1 //p" <<< "$kernel"; }

# Partition tables: the first 6 and the last 5 blocks of 4096 bytes of every disk
for disk in $disks; do
    sectors=$(adb shell "cat /sys/block/$disk/size" | tr -d '\r')
    [[ $sectors =~ ^[1-9][0-9]*$ && $sectors -ge 88 && $sectors -eq $((2 * $(kilobytes "$disk"))) ]] ||
        { echo "error: unknown size of $disk" >&2; exit 1; }
    save "gpt-main-$disk.img" $((6 * 4096)) "dd if=/dev/block/$disk bs=4096 count=6 2>/dev/null"
    save "gpt-backup-$disk.img" $((5 * 4096)) \
        "dd if=/dev/block/$disk bs=4096 skip=$((sectors / 8 - 5)) count=5 2>/dev/null"
done

for name in $names; do
    case $name in
        userdata | super | sd[a-z] | mmcblk* | loop* | dm-* | zram*) continue ;;
    esac
    size=$(adb shell "blockdev --getsize64 /dev/block/by-name/$name" | tr -d '\r') || size=
    save "$name.img" "$size" "dd if=/dev/block/by-name/$name bs=1048576 2>/dev/null"
done

for node in $unnamed; do
    save "$node.img" $((1024 * $(kilobytes "$node"))) "dd if=/dev/block/$node bs=1048576 2>/dev/null"
done

if [[ ${#failed[@]} -gt 0 ]]; then
    echo "THE BACKUP IS INCOMPLETE, don't continue with the installation. Missing: ${failed[*]}" >&2
    exit 1
fi
# A full disk or another program can still damage a file after it was checked.
sha256sum --check --quiet --strict SHA256SUMS ||
    { echo "THE BACKUP IS DAMAGED, don't continue with the installation" >&2; exit 1; }
touch COMPLETE
echo "Finished. Copy this directory to a second, encrypted medium."
