#!/bin/bash
# Boot the kernel sources of the ROM in QEMU and run the checks in init.c.
#
# This tests generic kernel code with the hardening options of the ROM. It doesn't test any
# driver of the tablet. qemu.config lists the differences to the ROM kernel.
#
# Usage: run_qemu.sh <kernel Image built with qemu.config> <compiled SELinux policy>
#                    <external/hardened_malloc> <kernel source>

set -o errexit -o nounset -o pipefail

here=$(realpath "$(dirname "${BASH_SOURCE[0]}")")
image=$(realpath "$1")
policy=$(realpath "$2")
malloc_source=$(realpath "$3")
kernel_source=$(realpath "$4")
cross=aarch64-linux-gnu-

work=$(mktemp -d)
trap 'rm -rf "$work"; [[ -z ${qemu:-} ]] || kill "$qemu" 2> /dev/null || true' EXIT
root=$work/root
mkdir -p "$root"/{lib,proc,sys,dev}

cp -r "$malloc_source" "$work/malloc"
sed -i 's/-std=c23/-std=c2x/' "$work/malloc/Makefile"
# Same settings as the Android build, but initialized by the first allocation because glibc doesn't do it
make -s -C "$work/malloc" CC=${cross}gcc CXX=${cross}g++ CONFIG_NATIVE=false CONFIG_WERROR=false \
    CONFIG_CXX_ALLOCATOR=false CONFIG_N_ARENA=1 CONFIG_STATS=true
cp "$work/malloc/out/libhardened_malloc.so" "$root/lib/"
${cross}gcc -O1 -fno-builtin -w -o "$root/malloc_test" "$here/malloc_test.c"
cp "$kernel_source/include/uapi/linux/dm-user.h" "$kernel_source/include/uapi/linux/android/binder.h" "$work/"
${cross}gcc -O2 -Wall -static -D'__packed=__attribute__((packed))' -I"$work" -o "$root/init" "$here/init.c"
libc=$(${cross}gcc -print-file-name=libc.so.6)
cp -L "$(dirname "$(realpath "$libc")")"/{libc.so.6,ld-linux-aarch64.so.1} "$root/lib/"
cp "$policy" "$root/sepolicy"
(cd "$root" && find . | cpio --quiet -o -H newc | gzip -1) > "$work/initramfs.gz"

mkfifo "$work/monitor.in" "$work/monitor.out"
log=$work/console.log
qemu-system-aarch64 -M virt,gic-version=3 -cpu cortex-a76 -smp 4 -m 3072 -nographic -no-reboot \
    -kernel "$image" -initrd "$work/initramfs.gz" -append "console=ttyAMA0 loglevel=7 ignore_loglevel" \
    -device qemu-xhci,id=xhci -nic none -serial "file:$log" \
    -monitor "pipe:$work/monitor" > /dev/null &
qemu=$!
exec 3> "$work/monitor.in"
cat "$work/monitor.out" > /dev/null &

deadline=$((SECONDS + 240))
seen=0
while kill -0 "$qemu" 2> /dev/null && ((SECONDS < deadline)); do
    events=$(grep -c '^USB-' "$log" 2> /dev/null || true)
    if ((${events:-0} > seen)); then
        if ((seen % 2 == 0)); then
            echo "device_add usb-kbd,id=kbd,bus=xhci.0" >&3
        else
            echo "device_del kbd" >&3
        fi
        seen=$((seen + 1))
    fi
    sleep 0.1
done
[[ -z ${LOG:-} ]] || cp "$log" "$LOG"

tr -d '\r' < "$log" | grep -oE '(PASS|FAIL|RESULT|Kernel [0-9]).*' || true
grep -q 'RESULT 0 failed' "$log"
