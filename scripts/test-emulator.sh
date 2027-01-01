#!/bin/bash
# Start the result of build-emulator.sh without a window and test it: start, SELinux, setup, launcher,
# every app once, restart. The pictures and logs have to be looked at as well.
#
# Usage: test-emulator.sh <source root> <directory for the results>
#
# Exits with 1 if a test failed, summary.txt lists all of them.

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
[[ $# -eq 2 ]] || die "usage: test-emulator.sh <source root> <results>"
rm -rf "$2"
mkdir -p "$2"
results=$(realpath "$2")
ANDROID_BUILD_TOP=$(realpath "$1")
ANDROID_PRODUCT_OUT=$ANDROID_BUILD_TOP/$EMULATOR_OUT/target/product/$EMULATOR_DEVICE
export ANDROID_BUILD_TOP ANDROID_PRODUCT_OUT
readonly PORT=5584
export ANDROID_SERIAL=emulator-$PORT
adb=$ANDROID_BUILD_TOP/$EMULATOR_OUT/host/linux-x86/bin/adb
emulator=$ANDROID_BUILD_TOP/prebuilts/android-emulator/linux-x86_64/emulator
[[ -x $adb && -x $emulator ]] || die "adb or the emulator is missing"

failed=0
check() { # <name> <command>...
    local name=$1
    shift
    if "$@" >> "$results/details.txt" 2>&1; then
        echo "ok      $name" | tee -a "$results/summary.txt"
    else
        echo "FAILED  $name" | tee -a "$results/summary.txt"
        failed=1
    fi
}
shell() { timeout 120 "$adb" shell "$@" < /dev/null; }
prop() { shell getprop "$1" | tr -d '\r'; }
is() { [[ $(prop "$1") == "$2" ]] || { echo "$1 is '$(prop "$1")' instead of '$2'"; return 1; }; }
picture() { timeout 60 "$adb" exec-out screencap -p > "$results/$1.png" < /dev/null || rm -f "$results/$1.png"; }
empty() { [[ ! -s $1 ]] || { head -n 40 "$1"; return 1; }; }

if [[ -r /dev/kvm && -w /dev/kvm ]]; then
    acceleration=on limit=20
else
    echo "note    no /dev/kvm, everything is very slow" | tee -a "$results/summary.txt"
    acceleration=off limit=90
fi

"$emulator" -port "$PORT" -no-window -no-audio -no-snapshot -wipe-data -gpu swiftshader_indirect \
    -accel "$acceleration" -cores 4 -memory 6144 -show-kernel > "$results/emulator.txt" 2>&1 &
process=$!
trap '"$adb" emu kill > /dev/null 2>&1 || true; sleep 5; kill "$process" 2> /dev/null || true; "$adb" kill-server || true' EXIT

wait_for_start() { # <name for the pictures, empty for none>
    local end=$((SECONDS + limit * 60)) i=0
    while [[ $(prop sys.boot_completed 2> /dev/null) != 1 ]]; do
        [[ $SECONDS -lt $end ]] || { echo "not started after $limit minutes"; return 1; }
        kill -0 "$process" || { echo "the emulator ended"; return 1; }
        # The boot animation is on the first pictures.
        [[ -z $1 || $i -ge 40 ]] || picture "$1-$(printf %02d "$i")"
        i=$((i + 1))
        sleep 2
    done
    echo "started after $((SECONDS - end + limit * 60)) seconds"
}
collect() { # <name>
    timeout 120 "$adb" logcat -b all -d > "$results/$1-logcat.txt" < /dev/null || true
    shell dmesg > "$results/$1-dmesg.txt" || true
    # The emulator has no UWB chip, its service for it ends again and again. The tablet doesn't have it.
    local uwb
    uwb=$(sed -nE 's/.* tid: ([0-9]+),.*hardware\.uwb-service <<<.*/\1/p' "$results/$1-logcat.txt" | sort -u | paste -sd '|')
    grep -hE 'FATAL EXCEPTION|Fatal signal|ANR in |WATCHDOG|kernel panic' "$results/$1-logcat.txt" |
        grep -vE "pid (${uwb:-none}) \\(android.hardwar\\)" > "$results/$1-crashes.txt" || true
    grep -hE 'avc: +denied' "$results/$1-logcat.txt" "$results/$1-dmesg.txt" | sort -u > "$results/$1-denials.txt" || true
}

as_root() {
    "$adb" root > /dev/null 2>&1 || true
    timeout 60 "$adb" wait-for-device
}
# Tap on the first button with one of these texts, in this order.
is_set() { # <namespace> <name> <value>
    [[ $(shell settings get "$1" "$2" | tr -d '\r') == "$3" ]]
}

press() { # <text>...
    shell uiautomator dump /data/local/tmp/window.xml > /dev/null 2>&1 || return 1
    shell cat /data/local/tmp/window.xml > "$results/window.xml" || return 1
    local place
    place=$(python3 -I - "$results/window.xml" "$@" << 'EOF'
import re
import sys
import xml.etree.ElementTree as ET

nodes = list(ET.parse(sys.argv[1]).iter("node"))
for text in sys.argv[2:]:
    for node in nodes:
        if text.lower() in (node.get("text", "").lower(), node.get("content-desc", "").lower()) \
                and node.get("enabled") == "true":
            left, top, right, bottom = map(int, re.findall(r"-?\d+", node.get("bounds")))
            print((left + right) // 2, (top + bottom) // 2)
            sys.exit()
sys.exit(1)
EOF
    ) || return 1
    # shellcheck disable=SC2086
    shell input tap $place
}

check "system starts" wait_for_start first
if [[ $failed -ne 0 ]]; then
    collect first
    exit 1
fi
sleep 20
as_root

# The settings of AOSP for an emulated tablet turn on the desktop windows, but not the freeform
# windows that they need, and SystemUI crashes. The tablet has neither. The desktop windows can't be
# turned off without a new build, so allow freeform windows.
shell settings put global enable_freeform_support 1 || true
# SdkSetup of the emulator marks the device as set up, the setup assistant ends at once then.
shell pm disable-user --user 0 com.android.sdksetup >> "$results/details.txt" 2>&1 || true
shell pm enable --user 0 app.grapheneos.setupwizard >> "$results/details.txt" 2>&1 || true
shell settings put secure user_setup_complete 0 || true
shell settings put global device_provisioned 0 || true
# "adb reboot" doesn't tell the services, and the package manager saves its state after 10 seconds.
sleep 20
shell sync
"$adb" reboot
sleep 20
check "restart before the setup" wait_for_start start
sleep 60
picture setup
as_root
collect start

check "SELinux is enforcing" bash -c '[[ $("$0" shell getenforce | tr -d "\r") == Enforcing ]]' "$adb"
check "no crash while starting" empty "$results/start-crashes.txt"
check "security patch level" is ro.build.version.security_patch 2026-12-05
check "storage is encrypted" is ro.crypto.state encrypted
check "boot animation of BasaltOS" bash -c \
    'cmp <("$0" shell cat /product/media/bootanimation.zip | sha256sum) <(sha256sum < "$1")' \
    "$adb" "$BASALT_DIR/device/basalt/nabu/media/bootanimation.zip"
check "setup assistant is shown" bash -c \
    '"$0" shell dumpsys activity activities | grep -m 1 -i "ResumedActivity.*setupwizard"' "$adb"
for ((i = 1; i <= 15; i++)); do
    press "Set up without Wi-Fi" Next Skip Start Continue Done Finish >> "$results/details.txt" 2>&1 || true
    sleep 4
    ! is_set global device_provisioned 1 || break
    picture "setup-$(printf %02d "$i")"
done
check "setup assistant finishes" is_set global device_provisioned 1
grep -iE 'bootanim|audioserver' "$results/start-logcat.txt" > "$results/boot-sound.txt" || true

# Skip the setup and look at the system behind it.
shell settings put global device_provisioned 1
shell settings put secure user_setup_complete 1
setup=$(shell pm list packages | tr -d '\r' | sed -n 's/^package:\(.*setupwizard.*\)$/\1/p' | head -n 1)
[[ -z $setup ]] || shell pm disable-user "$setup" > /dev/null || true
shell svc power stayon true || true
shell input keyevent KEYCODE_WAKEUP
shell wm dismiss-keyguard || true
shell input keyevent KEYCODE_HOME
sleep 15
# The look, in the light and the dark theme
look() { # <suffix for the pictures>
    shell input keyevent KEYCODE_HOME
    sleep 8
    picture "home$1"
    shell am start -W -n basalt.home/.AllAppsActivity >> "$results/details.txt" 2>&1 || true
    sleep 5
    picture "app-list$1"
    shell input keyevent KEYCODE_HOME
    shell cmd statusbar expand-settings || true
    sleep 4
    picture "quick-settings$1"
    shell cmd statusbar collapse || true
    local window
    for window in basalt.home/.SearchActivity basalt.home/.ClockSettingsActivity \
        basalt.weather/.PlaceActivity basalt.note/.NoteActivity; do
        # NoteActivity doesn't allow pictures of its window, it is black.
        shell am start -W -n "$window" --ei appWidgetId "${clock:-0}" >> "$results/details.txt" 2>&1 || true
        sleep 4
        picture "window-${window##*.}$1"
        shell input keyevent KEYCODE_HOME
        sleep 2
    done
    shell input keyevent KEYCODE_SLEEP
    # The lock comes 5 seconds after the display is off.
    sleep 10
    shell input keyevent KEYCODE_WAKEUP
    sleep 4
    picture "lock-screen$1"
    shell wm dismiss-keyguard || true
    sleep 2
}
# The settings of the clock belong to one clock on the home screen.
clock=$(shell dumpsys appwidget | tr -d '\r' | sed -n '/^Widgets:/,/^Hosts:/p' |
    awk '/^ *\[[0-9]+\] id=/ { sub(".*id=", ""); id = $0 } /provider=.*ClockWidget/ { print id; exit }')
look ""
shell cmd uimode night yes > /dev/null
sleep 5
look -dark
shell cmd uimode night no > /dev/null
sleep 5
shell settings put system accelerometer_rotation 0 || true
shell settings put system user_rotation 1 || true
sleep 6
picture home-rotated
shell settings put system user_rotation 0 || true
sleep 4
shell dumpsys appwidget > "$results/widgets.txt" || true
check "widgets of BasaltOS are on the home screen" bash -c \
    'for name in basalt.home basalt.weather basalt.note; do sed -n "/^Widgets:/,/^Hosts:/p" "$0" | grep -q "$name" || { echo "$name is missing"; exit 1; }; done' \
    "$results/widgets.txt"
collect look
# Only what is new since the start
grep -vxFf "$results/start-crashes.txt" "$results/look-crashes.txt" > "$results/look-new.txt" || true
check "no crash in the look" empty "$results/look-new.txt"

timeout 120 "$adb" logcat -b all -c || true
shell cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER |
    tr -d '\r' | grep -oE '[A-Za-z0-9_.]+/[A-Za-z0-9_.$]+' | sort -u > "$results/apps.txt" || true
check "apps are listed" test -s "$results/apps.txt"
while read -r app; do
    shell am start -W -n "'$app'" >> "$results/details.txt" 2>&1 || true
    sleep 5
    picture "app-${app%%/*}"
    shell input keyevent KEYCODE_HOME
done < "$results/apps.txt"
for page in SETTINGS SECURITY_SETTINGS PRIVACY_SETTINGS WIFI_SETTINGS DISPLAY_SETTINGS DEVICE_INFO_SETTINGS; do
    shell am start -W -a "android.settings.$page" >> "$results/details.txt" 2>&1 || true
    sleep 5
    picture "settings-$page"
done
collect apps
check "no app crashes" empty "$results/apps-crashes.txt"

shell setprop persist.basalt.test 1 || true
shell touch /data/local/tmp/basalt-test
shell sync
"$adb" reboot
sleep 20
check "restart" wait_for_start restart
sleep 30
picture restart
as_root
check "data is still there" shell ls /data/local/tmp/basalt-test
collect restart
check "no crash after the restart" empty "$results/restart-crashes.txt"

# Two videos of the start up to the launcher: one from the emulator, and one from Android itself, that
# begins later. No pictures meanwhile, they slow the boot animation down.
show_launcher() {
    sleep 25
    shell input swipe 600 1700 600 500 300
    sleep 4
    shell input keyevent KEYCODE_HOME
    sleep 4
}
"$adb" reboot
"$adb" emu screenrecord start --time-limit 170 --bit-rate 12000000 "$results/video-emulator.webm" \
    >> "$results/details.txt" 2>&1 || true
sleep 10
check "restart for the first video" wait_for_start ""
show_launcher
"$adb" emu screenrecord stop >> "$results/details.txt" 2>&1 || true
sleep 10
as_root
"$adb" reboot
sleep 5
(
    timeout 300 "$adb" wait-for-device
    for ((i = 1; i <= 100; i++)); do
        # Ends at once with an error as long as the encoder isn't there.
        timeout 200 "$adb" shell screenrecord --time-limit 120 --bit-rate 12000000 /data/local/tmp/start.mp4 \
            < /dev/null >> "$results/details.txt" 2>&1 && break
        sleep 0.3
    done
) &
recorder=$!
check "restart for the second video" wait_for_start ""
show_launcher
shell pkill -INT screenrecord || true
wait "$recorder" || true
"$adb" pull /data/local/tmp/start.mp4 "$results/video-android.mp4" >> "$results/details.txt" 2>&1 || true
check "videos of the start" ls -l "$results/video-emulator.webm" "$results/video-android.mp4"
exit "$failed"
