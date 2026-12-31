#!/bin/bash
# Test BasaltRecovery on the computer, on bootable/recovery with the patches of this repository.
#
# 1. recovery.cpp: pages, touch and keys against small stand-ins for the recovery, pictures compared
#    with frames.sha256 (made with this script, FRAMES=new writes them again)
# 2. ui/: the real recovery_ui and minui, only display and input are replaced
#
# Ubuntu 24.04: clang android-libbase-dev android-liblog-dev libpng-dev libdrm-dev
#
# Usage: run.sh <bootable/recovery> <new directory>

set -o errexit -o nounset -o pipefail
[[ $# -eq 2 && ! -e $2 ]] || { sed -n '/^# Usage/s/^# //p' "$0" >&2; exit 2; }
T=$(cd "$(dirname "$0")" && pwd); D=$T/ui; R=$(cd "$1" && pwd); mkdir -p "$2"; O=$(cd "$2" && pwd)

mkdir "$O/frames"
clang++ -std=c++20 -Wall -Wextra -Werror -O2 -pthread -Wl,--wrap=ioctl -I"$T/shim" -I"$R/recovery_ui/basalt" \
    "$T/recovery.cpp" "$R"/recovery_ui/basalt/*.cpp -o "$O/recovery"
"$O/recovery" "$O/frames"
cd "$O/frames"
[[ ${FRAMES:-} != new ]] || sha256sum -- *.rgb > "$T/frames.sha256"
sha256sum --quiet --check "$T/frames.sha256"
echo "PASS $(wc -l < "$T/frames.sha256") pictures"

mkdir -p "$O/mg" "$O/res"; cp "$R"/fonts/18x32.png "$O/res/font.png"; cp "$R"/res-xxhdpi/images/* "$O/res/"
cp "$R"/minui/{graphics.cpp,graphics.h,resources.cpp} "$O/mg/"
sed 's/class FakeB/class MinuiBackendDrm/' "$D/backend.h" > "$O/mg/graphics_drm.h"
printf '#pragma once\n#include "graphics.h"\n#include "graphics_drm.h"\nclass MinuiBackendFbdev : public MinuiBackendDrm {};\n' > "$O/mg/graphics_fbdev.h"
echo '#pragma once' > "$O/mg/graphics_drm_qti.h"
sed 's/FakeB/MinuiBackendDrm/g;s/backend.h/graphics_drm.h/' "$D/backend.cpp" > "$O/mg/backend.cpp"; cp "$D/events.cpp" "$O/mg/"
sed -i "s@\"/res/images@\"$O/res@" "$O/mg/resources.cpp"; sed "s@\"/res/images@\"$O/res@" "$R/otautil/paths.cpp" > "$O/mg/paths.cpp"
F=(-std=gnu++20 -O1 -g -fPIC -Wall -Wextra -Werror -Wno-unused-parameter -D_FILE_OFFSET_BITS=64 -DRECOVERY_API_VERSION=3 "-I$R/recovery_ui/include" "-I$R/minui/include" "-I$R/otautil/include" -I/usr/include/android -include cstdarg -include unistd.h -include "$D/compat.h")
U="$R/recovery_ui"; objs=(); i=0
for f in "$U"/{device,screen_ui,stub_ui,ui}.cpp "$U/basalt/surface.cpp" "$O/mg/paths.cpp" "$D/stubs.cpp"; do i=$((i+1)); clang++ "${F[@]}" -c "$f" -o "$O/u$i.o" & objs+=("$O/u$i.o"); done
for f in graphics resources backend events; do clang++ "${F[@]}" -w -I"$O/mg" -c "$O/mg/$f.cpp" -o "$O/m$f.o" & objs+=("$O/m$f.o"); done; wait
L=(-L/usr/lib/x86_64-linux-gnu/android "-Wl,-rpath,/usr/lib/x86_64-linux-gnu/android" -lbase)
clang++ -shared -Wl,-soname,librecovery_ui.so -Wl,--no-undefined "${objs[@]}" "${L[@]}" -lpng -lz -pthread -o "$O/librecovery_ui.so"
clang++ "${F[@]}" -shared -Wl,--wrap=ioctl -Wl,--no-undefined "$U"/basalt/{device,panel,touch}.cpp -o "$O/librecovery_ui_ext.so" -L"$O" -Wl,-rpath,"$O" -lrecovery_ui "${L[@]}"
clang++ "${F[@]}" -Wl,--export-dynamic "$D/drive.cpp" -o "$O/drive" -L"$O" -Wl,-rpath,"$O" -lrecovery_ui "${L[@]}" -ldl -pthread
echo "PASS librecovery_ui.so and librecovery_ui_ext.so without missing symbols"

failed=0
for m in corner hidden stock same stale print; do
    for r in 90 270 0; do
        mkdir "$O/$m-$r"
        echo "== $m, $r degrees"
        log=$(timeout 60 "$O/drive" "$O/librecovery_ui_ext.so" "$O/$m-$r" $r $m 2>&1) || log+=$'\nFAIL aborted'
        grep '^PASS\|^FAIL' <<< "$log"
        ! grep -q '^FAIL' <<< "$log" || failed=1
    done
done
exit $failed
