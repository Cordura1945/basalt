#!/bin/bash
# Turn a new Ubuntu 24.04 server into a build machine. Paste this file as "user data" when
# the server is created, or run it once as root.
#
# It installs the packages and starts a service that waits for /root/basalt.bundle, then
# downloads the sources and builds the kernel and an unsigned user build. Upload with
#   scp basalt.bundle root@<address>:/root/
# or with the upload button of an SSH window in the browser. The file is also found in
# /home/<user>/.
#
# Can run at every start of the server, as the startup scripts of Google Cloud do. A newer
# basalt.bundle replaces the source code at the next start of the service, and all steps run
# again.
#
# Settings in /etc/basalt.conf, optional (scripts/azure-start.sh writes them):
#   BASALT_REPORT=<URL>/           status.txt, basalt-logs.tar.gz and, in a directory with the
#                                  build number, the finished build are uploaded to this URL
#   BASALT_REPORT_QUERY=?<query>   is added after the file name
#   BASALT_REPORT_HEADER=<header>  is sent with every upload
#   REPOSITORY=<URL>               the script that wrote the settings gets the source code at
#                                  every start and starts the service itself. The build looks
#                                  for newer source code there before the longest step, and for
#                                  90 minutes after an error, then it continues with it
#
# An Azure server stops itself when nothing is being built, if it has the permission.
#
# basalt-status            shows the current step and the last lines of the log
# sudo basalt-build retry       continues after an error, finished steps are skipped
#
# Everything needed to look for an error is in basalt-logs.tar.gz afterwards, in the
# directory of the upload.
# No keys are created here: a rented server is not a good place for them.

set -o errexit -o nounset -o pipefail
[[ $EUID -eq 0 ]] || { echo "run this as root" >&2; exit 1; }

export DEBIAN_FRONTEND=noninteractive
readonly PACKAGES=(bc binutils-arm-linux-gnueabi bison build-essential cpio curl
    device-tree-compiler flex fontconfig gawk gcc-aarch64-linux-gnu git git-lfs gnupg
    libssl-dev m4 openssh-client openssl patch python3 repo rsync unzip zip)
for try in 1 2 3 4 5; do
    apt-get -o DPkg::Lock::Timeout=300 update &&
        apt-get -o DPkg::Lock::Timeout=300 install -y --no-install-recommends "${PACKAGES[@]}" && break
    [[ $try -lt 5 ]] || { echo "could not install the packages" >&2; exit 1; }
    sleep 20
done

# The sandbox of the Android build needs user namespaces, Ubuntu 24.04 blocks them.
echo "kernel.apparmor_restrict_unprivileged_userns = 0" > /etc/sysctl.d/60-basalt.conf
sysctl --quiet --load /etc/sysctl.d/60-basalt.conf || true

# Linking and the analysis need more memory than small servers have.
memory=$(awk '/^(MemTotal|SwapTotal)/ {sum += $2} END {print int(sum / 1048576)}' /proc/meminfo)
if [[ $memory -lt 90 && ! -e /swapfile ]]; then
    fallocate -l "$((96 - memory))G" /swapfile
    chmod 600 /swapfile
    mkswap /swapfile > /dev/null
    echo "/swapfile none swap sw 0 0" >> /etc/fstab
    swapon /swapfile
fi
# Compressed swap in memory: the analysis alone needs about 30 GB and spent much of its time
# waiting for the disk. Only faster, the build also works without it.
for setting in compressor=zstd max_pool_percent=30 enabled=1; do
    echo "${setting#*=}" > "/sys/module/zswap/parameters/${setting%=*}" || true
done 2> /dev/null

# The build runs as a normal user and can't use the space that is reserved for root, 5% of the
# disk by default.
[[ $(findmnt --noheadings --output FSTYPE /) != ext4 ]] ||
    tune2fs -m 1 "$(findmnt --noheadings --output SOURCE /)" > /dev/null

id builder > /dev/null 2>&1 || useradd --create-home --shell /bin/bash builder
mkdir -p /srv/basalt/steps
chown builder: /srv/basalt /srv/basalt/steps
# A script that is running keeps its old file this way.
rm -f /usr/local/bin/basalt-{build,status,report,stop,guard}

cat > /usr/local/bin/basalt-report <<'EOF'
#!/bin/bash
# Upload the status and the logs, started by basalt-report.timer.
# "basalt-report release <directory>" uploads a finished build instead and prints where to.
# "basalt-report files <directory>" does the same with any other files.
set -o errexit -o nounset -o pipefail
[[ ! -e /etc/basalt.conf ]] || source /etc/basalt.conf
if [[ -z ${BASALT_REPORT:-} ]]; then
    [[ $# -gt 0 ]] || exit 0
    echo "error: BASALT_REPORT is empty, there is no place for the upload" >&2
    exit 1
fi
readonly DIR=/var/lib/basalt-report LOGS=/root/basalt-logs.tar.gz
mkdir -p "$DIR"

upload() { # <file> <name> <type> [other options]
    curl "${@:4}" --fail --silent --show-error --retry 5 --max-time 1800 --output /dev/null \
        --header "Content-Type: $3" ${BASALT_REPORT_HEADER:+--header "$BASALT_REPORT_HEADER"} \
        --upload-file "$1" "$BASALT_REPORT$2${BASALT_REPORT_QUERY:-}"
}

if [[ $# -gt 0 ]]; then
    cd "$2"
    name=$(basename "$2")
    required=(build-info.txt)
    [[ $1 != release ]] || required+=(manifest.xml nabu-otatools.zip nabu-target_files.zip)
    for file in "${required[@]}"; do
        [[ -s $file ]] || { echo "error: $2/$file is missing" >&2; exit 1; }
        [[ $file != *.zip ]] || unzip -tqq "$file" || { echo "error: $2/$file is damaged" >&2; exit 1; }
    done
    parts=$(mktemp -d /srv/basalt/parts.XXXXXX)
    trap 'rm -rf "$parts"' EXIT
    find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%P\n' | sort > "$parts/list"
    xargs -d '\n' sha256sum -- < "$parts/list" > SHA256SUMS
    # A new server can use a number again that is already there. Every build gets its own directory,
    # only an interrupted upload of the same build continues in the old one.
    place=$DIR/place-$(sha256sum < SHA256SUMS | cut -c1-64)
    if [[ -s $place ]]; then
        name=$(cat "$place")
    else
        for ((try = 2; ; try++)); do
            # Refused with 409 or 412 if the file exists. The server isn't allowed to look.
            answer=$(upload build-info.txt "$name/build-info.txt" application/octet-stream \
                --header 'If-None-Match: *' --write-out '%{http_code}') && break
            [[ $answer == 409 || $answer == 412 ]] && [[ $try -lt 100 ]] || exit 1
            name=$(basename "$2")-$try
        done
        echo "$name" > "$place"
    fi
    while IFS= read -r file; do
        # Azure takes at most 5000 MiB in one upload. "cat file.part-*" puts the parts together.
        if [[ $(stat -c %s "$file") -gt ${MAX_UPLOAD:=4194304000} ]]; then
            split --bytes="$MAX_UPLOAD" --numeric-suffixes "$file" "$parts/$file.part-"
            for part in "$parts/$file.part-"*; do
                upload "$part" "$name/${part##*/}" application/octet-stream
                rm "$part"
            done
        else
            upload "$file" "$name/$file" application/octet-stream
        fi
    done < "$parts/list"
    # Last, so that it only exists when nothing is missing.
    upload SHA256SUMS "$name/SHA256SUMS" text/plain
    echo "$name"
    exit 0
fi

exec 9> "$DIR/lock"
flock 9

if [[ -e $LOGS && ! $DIR/uploaded -nt $LOGS ]]; then
    touch "$DIR/uploading"
    upload "$LOGS" basalt-logs.tar.gz application/gzip
    mv "$DIR/uploading" "$DIR/uploaded"
fi
{ date -u '+Updated %F %T UTC'; basalt-status; } > "$DIR/status.txt"
upload "$DIR/status.txt" status.txt "text/plain; charset=utf-8"
EOF

cat > /usr/local/bin/basalt-stop <<'EOF'
#!/bin/bash
# Stop this Azure server so that only its disk costs money. A normal shutdown isn't enough.
set -o errexit -o nounset -o pipefail
readonly METADATA=http://169.254.169.254/metadata
ask() { curl --fail --silent --show-error --noproxy '*' --max-time 30 --header Metadata:true "$METADATA/$1"; }
server=$(ask "instance/compute/resourceId?api-version=2021-02-01&format=text")
token=$(ask "identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fmanagement.azure.com%2F" |
    python3 -c 'import json, sys; print(json.load(sys.stdin)["access_token"])')
curl --fail --silent --show-error --max-time 60 --request POST --data '' \
    --header @<(echo "Authorization: Bearer $token") \
    "https://management.azure.com$server/deallocate?api-version=2024-07-01"
EOF

cat > /usr/local/bin/basalt-guard <<'EOF'
#!/bin/bash
# Stop the server when nothing is being built, started by basalt-guard.timer.
set -o nounset -o pipefail
# This number is the same on all Azure servers.
[[ $(cat /sys/class/dmi/id/chassis_asset_tag 2> /dev/null) == 7783-7084-3265-9085-8269-3286-77 ]] || exit 0
uptime=$(cut -d. -f1 /proc/uptime)
[[ $uptime -ge 900 ]] || exit 0
for unit in basalt-build basalt-update; do
    [[ $(systemctl is-active "$unit") != @(active|activating|deactivating) ]] || exit 0
done
# The setup can still be running after the start.
[[ $uptime -ge 3600 || $(systemctl is-active cloud-final) != activating ]] || exit 0
status() { echo "$(date -u '+%F %T UTC')  $*" >> /srv/basalt/status; }
status "nothing to do, stopping the server"
basalt-report || true
if ! error=$(basalt-stop 2>&1); then
    status "THE SERVER COULD NOT BE STOPPED and still costs money: $error"
    basalt-report || true
    exit 1
fi
EOF

cat > /usr/local/bin/basalt-build <<'EOF'
#!/bin/bash
# Started by basalt-build.service. "basalt-build retry" starts the service again.
set -o nounset -o pipefail
readonly BASE=/srv/basalt VARIANT=user
[[ ${1:-} != retry ]] || { systemctl reset-failed basalt-build; exec systemctl start --no-block basalt-build; }

# runuser and su would reset the limit for open files of the service to 1024.
as_builder() {
    setpriv --reuid=builder --regid=builder --init-groups \
        env HOME=/home/builder USER=builder LOGNAME=builder SHELL=/bin/bash LANG=C.UTF-8 "$@"
}
status() { echo "$(date -u '+%F %T UTC')  $*" | tee -a "$BASE/status"; }

# Succeeds if there is newer source code in the repository, and starts again with it.
readonly GET_SOURCE=/var/lib/cloud/scripts/per-boot/basalt.sh
update_source() {
    local branch commit
    [[ -x $GET_SOURCE && -d /opt/basalt/.git ]] || return 1
    branch=$(source /etc/basalt.conf && echo "$BRANCH") || return 1
    timeout 5m git -C /opt/basalt fetch --quiet origin || return 1
    # The same choice as in the script that azure-start.sh writes.
    ! git -C /opt/basalt cat-file -e origin/HEAD:scripts/azure-start.sh 2> /dev/null || branch=HEAD
    commit=$(git -C /opt/basalt rev-parse "origin/$branch") || return 1
    # Every commit is only tried once, otherwise a mistake here could go on forever.
    [[ $commit != "$(cat "$BASE/commit")" && $commit != "$(cat "$BASE/tried" 2> /dev/null)" ]] || return 1
    echo "$commit" > "$BASE/tried"
    systemd-run --quiet --collect --unit=basalt-update "$GET_SOURCE" || return 1
    status "found newer source code, starting again with it"
}

finish() { # <message> <exit code>
    status "$1"
    local files=(status) f
    for f in log emulator/build/{error.log,soong.log,verbose.log.gz,build_error} src/out/error.log src/out/soong.log src/out/verbose.log.gz src/out/build_error \
        src/out/soong/soong.nabu.{variables,extra.variables}; do
        [[ ! -e $BASE/$f ]] || files+=("$f")
    done
    local logs
    logs=$(cat "$BASE/upload-dir")/basalt-logs.tar.gz
    # Make stops at the first file that two modules install, this list shows all of them.
    if [[ $2 -ne 0 && -s $BASE/src/out/soong/installs-nabu.mk ]]; then
        grep -E '^out/[^ ]+:' "$BASE/src/out/soong/installs-nabu.mk" | cut -d ' ' -f 1-2 > "$BASE/installs" || true
        files+=(installs)
    fi
    # The build files of the whole tree show whether similar errors follow.
    local list=$BASE/src/out/.module_paths/Android.bp.list
    if [[ $2 -ne 0 && -s $list ]]; then
        files+=(-C "$BASE/src" build/blueprint external/{go-cmp,golang-protobuf,pogreb,starlark-go} -T "$list")
    fi
    tar -C "$BASE" --exclude=.git -czf "$logs" "${files[@]}"
    chown --reference="$(dirname "$logs")" "$logs"
    status "The server costs money until it is stopped or deleted. Download $logs first."
    if [[ $2 -ne 0 && -x $GET_SOURCE ]]; then
        status "waiting up to 90 minutes for a correction"
        basalt-report || true
        local i
        for ((i = 0; i < 30; i++)); do
            ! update_source || exit 0
            sleep "${UPDATE_DELAY:-180}"
        done
    fi
    basalt-report || true
    exit "$2"
}

step() { # <name> <attempts> <time limit of an attempt> <command>...
    local name=$1 attempts=$2 limit=$3 try
    shift 3
    [[ ! -e $BASE/steps/$name ]] || return 0
    for ((try = 1; try <= attempts; try++)); do
        status "$name: started (attempt $try of $attempts)"
        if as_builder timeout --kill-after=5m "$limit" "$@" >> "$BASE/log" 2>&1; then
            touch "$BASE/steps/$name"
            status "$name: finished"
            return 0
        fi
        # Errors in the build files don't go away by themselves.
        ! tail -n 20 "$BASE/log" | grep -q "soong bootstrap failed" || break
        sleep "${RETRY_DELAY:-60}"
    done
    finish "$name: FAILED" 1
}

# The first disk is full of the build for the tablet, so the emulator gets a second one. Only a
# disk without any content is formatted.
readonly EMULATOR=$BASE/emulator
prepare_disk() {
    local disk i
    mkdir -p "$EMULATOR"
    for ((i = 0; i < 120; i++)); do
        udevadm settle || true
        mountpoint --quiet "$EMULATOR" || mount LABEL=basalt-emulator "$EMULATOR" 2> /dev/null || true
        if mountpoint --quiet "$EMULATOR"; then
            rm -rf "$EMULATOR/out" # From a first attempt, with paths that don't work
            mkdir -p "$EMULATOR/build" "$BASE/src/out_emulator"
            mountpoint --quiet "$BASE/src/out_emulator" ||
                mount --bind "$EMULATOR/build" "$BASE/src/out_emulator" || finish "second disk: FAILED" 1
            chown builder: "$EMULATOR" "$EMULATOR/build"
            return 0
        fi
        while read -r disk; do
            [[ $(lsblk --noheadings --list "$disk" | wc -l) -eq 1 ]] || continue
            [[ -z $(wipefs --no-act "$disk" 2>&1) ]] || continue
            status "formatting the empty disk $disk"
            mkfs.ext4 -q -m 0 -L basalt-emulator "$disk" >> "$BASE/log" 2>&1
            continue 2
        done < <(lsblk --bytes --nodeps --noheadings --paths --output NAME,TYPE,SIZE |
            awk '$2 == "disk" && $3 >= 200 * 2 ^ 30 {print $1}')
        [[ $i -gt 0 ]] || { status "waiting for a second disk with at least 200 GB"; basalt-report || true; }
        sleep "${DISK_DELAY:-30}"
    done
    finish "second disk: FAILED, none was attached" 0
}

# The first disk has no room for many builds. All but the last one go to the second disk, if there is one.
move_earlier_builds() {
    local last release place=$EMULATOR/releases
    mkdir -p "$EMULATOR"
    mountpoint --quiet "$EMULATOR" || mount LABEL=basalt-emulator "$EMULATOR" 2> /dev/null || return 0
    last=$(cat "$BASE/src/releases/last-build" 2> /dev/null) || return 0
    mkdir -p "$place" && chown builder: "$place"
    for release in "$BASE"/src/releases/20*; do
        [[ -d $release && ${release##*/} != "$last" && ! -e $place/${release##*/} ]] || continue
        status "moving the build ${release##*/} to the second disk"
        if ! { as_builder cp -a "$release" "$place/new" && as_builder mv "$place/new" "$place/${release##*/}"; } >> "$BASE/log" 2>&1; then
            rm -rf "$place/new"
            status "moving: FAILED, the build stays where it is"
            return 0
        fi
        as_builder rm -rf "$release"
    done
}

emulator() {
    local place result
    # Only test the finished build again, with the test of this commit.
    if [[ $task == emulator-test ]]; then
        [[ -d $(cat "$EMULATOR/build/last-emulator") ]] || finish "emulator-test: FAILED, there is no build" 1
        touch "$BASE/steps/emulator-build" "$BASE/steps/emulator-upload"
    fi
    step emulator-build 2 3d env KEEP_GOING=1 GOMEMLIMIT=50GiB \
        "$BASE/basalt/scripts/build-emulator.sh" "$BASE/src"
    result=$(cat "$EMULATOR/build/last-emulator")
    if [[ ! -e $BASE/steps/emulator-upload ]]; then
        status "emulator-upload: started"
        place=$(basalt-report files "$result" 2>> "$BASE/log") || finish "emulator-upload: FAILED" 1
        touch "$BASE/steps/emulator-upload"
        status "emulator-upload: finished, uploaded to $place/"
    fi
    # The libraries of the emulator, and the permission to use the virtualization of the processor.
    apt-get -o DPkg::Lock::Timeout=300 install -y --no-install-recommends libasound2t64 libdbus-1-3 \
        libegl1 libgl1 libnss3 libpulse0 libx11-xcb1 libxcb-cursor0 libxcomposite1 libxcursor1 libxi6 \
        libxkbcommon-x11-0 libxkbfile1 libxtst6 >> "$BASE/log" 2>&1 || status "packages for the emulator are missing"
    ! getent group kvm > /dev/null || usermod --append --groups kvm builder
    status "emulator-test: started"
    if as_builder timeout --kill-after=5m 3h "$BASE/basalt/scripts/test-emulator.sh" "$BASE/src" \
        "$result-test" >> "$BASE/log" 2>&1; then
        status "emulator-test: finished"
    else
        status "emulator-test: found problems"
    fi
    cp "$result/build-info.txt" "$result-test/"
    place=$(basalt-report files "$result-test" 2>> "$BASE/log") || finish "emulator-test: FAILED, no upload" 1
    finish "emulator finished, results uploaded to $place/" 0
}

# Succeeds if there is source code to build. Takes over a new or changed basalt.bundle. An
# incomplete upload can't be cloned and is ignored.
receive_source() {
    local bundle commit
    for bundle in /root/basalt.bundle /home/*/basalt.bundle; do
        [[ -s $bundle ]] || continue
        commit=$(git bundle list-heads "$bundle" HEAD 2> /dev/null | cut -d' ' -f1)
        [[ -n $commit && $commit != "$(cat "$BASE/commit" 2> /dev/null)" ]] || continue
        rm -rf "$BASE/basalt.new"
        cp "$bundle" "$BASE/basalt.bundle" && chown builder: "$BASE/basalt.bundle" &&
            as_builder git clone --quiet "$BASE/basalt.bundle" "$BASE/basalt.new" 2> /dev/null ||
            continue
        rm -rf "$BASE/basalt" "$BASE"/steps/*
        mv "$BASE/basalt.new" "$BASE/basalt"
        dirname "$bundle" > "$BASE/upload-dir"
        echo "$commit" > "$BASE/commit"
        status "source code received, commit ${commit:0:12}"
    done
    [[ -d $BASE/basalt ]]
}

if ! receive_source; then
    status "waiting for basalt.bundle"
    until receive_source; do
        sleep 10
    done
fi

as_builder git config --global user.name builder
as_builder git config --global user.email builder@invalid
as_builder git config --global color.ui false
as_builder mkdir -p "$BASE/src"
cd "$BASE/src"

# "emulator" builds and tests the version for the Android emulator instead, "emulator-test" only tests
# the last one again.
task=$(cat "$BASE/basalt/scripts/server-task" 2> /dev/null)
[[ $task != emulator* ]] || prepare_disk
[[ $task != emulator-test ]] || emulator
if [[ $task == emulator ]]; then
    # An earlier build is mostly replaced.
    [[ -s $EMULATOR/build/last-emulator ]] && space=30 || space=150
    step check-host 1 10m env BASALT_NEEDED_GB=$space "$BASE/basalt/scripts/check-host.sh" "$EMULATOR"
else
    move_earlier_builds
    step check-host 1 10m "$BASE/basalt/scripts/check-host.sh" "$BASE/src"
fi
step sync 4 12h "$BASE/basalt/scripts/sync.sh" "$BASE/src" -j8
[[ $task != emulator ]] || emulator
step kernel 1 6h "$BASE/basalt/scripts/build-kernel.sh" "$BASE/src"
[[ -e $BASE/steps/build ]] || ! update_source || exit 0
# The build needs most of the disk. This shows what could be deleted.
{ df -h "$BASE"; as_builder du --one-file-system --human-readable --max-depth=2 --threshold=1G "$BASE/src" 2>&1 | sort --human-numeric-sort; } >> "$BASE/log" || true
# KEEP_GOING collects as many errors as possible in one paid run. The second attempt only
# repeats what failed, that helps when a program was ended because of too little memory.
# Without GOMEMLIMIT the analysis lets its garbage grow to twice what it needs, more than there is.
step build 2 3d env KEEP_GOING=1 GOMEMLIMIT=50GiB "$BASE/basalt/scripts/build.sh" "$BASE/src" "$VARIANT"
# The server stops afterwards and nothing can connect to it, so the files have to leave it now.
if grep -q ^BASALT_REPORT= /etc/basalt.conf 2> /dev/null && [[ ! -e $BASE/steps/export ]]; then
    # build.sh writes this file last.
    release=$BASE/src/releases/$(cat "$BASE/src/releases/last-build")
    status "export: started"
    if ! as_builder "$BASE/basalt/tools/check_target_files.py" "$release" "$VARIANT" >> "$BASE/log" 2>&1 ||
        ! place=$(basalt-report release "$release" 2>> "$BASE/log"); then
        finish "export: FAILED" 1
    fi
    touch "$BASE/steps/export"
    status "export: finished, uploaded to $place/"
elif [[ ! -e $BASE/steps/export ]]; then
    status "export: not set up, the build stays on this server"
fi
finish "build finished, unsigned files are in $BASE/src/releases" 0
EOF

cat > /usr/local/bin/basalt-status <<'EOF'
#!/bin/bash
cat /srv/basalt/status 2> /dev/null || echo "not started yet"
echo "---"
# With KEEP_GOING the build goes on after an error, show the first ones early.
grep -aE '^FAILED: |(^|[ :])error: ' /srv/basalt/log 2> /dev/null | sort -u | head -n 60 | cut -c1-300
echo "---"
tail -n 15 /srv/basalt/log 2> /dev/null | tr '\r' '\n' | tail -n 15 | cut -c1-200
df -h /srv/basalt | tail -n 1
free -h
uptime
grep -i zswap /proc/meminfo
ps -eo rss,etime,comm --sort=-rss | head -n 5
EOF
chmod 755 /usr/local/bin/basalt-{build,status,report,stop,guard}

cat > /etc/systemd/system/basalt-build.service <<'EOF'
[Unit]
Description=Basalt build
Wants=network-online.target
After=network-online.target

[Service]
ExecStart=/usr/local/bin/basalt-build
LimitNOFILE=65536
TasksMax=infinity
# Without this, systemd ends the whole build when the system runs out of memory once.
OOMPolicy=continue
TimeoutStopSec=30

[Install]
WantedBy=multi-user.target
EOF
cat > /etc/systemd/system/basalt-report.service <<'EOF'
[Unit]
Description=Upload the status of the Basalt build

[Service]
Type=oneshot
ExecStart=/usr/local/bin/basalt-report
EOF
cat > /etc/systemd/system/basalt-report.timer <<'EOF'
[Unit]
Description=Upload the status of the Basalt build regularly

[Timer]
OnActiveSec=10
OnUnitInactiveSec=2min

[Install]
WantedBy=timers.target
EOF
cat > /etc/systemd/system/basalt-guard.service <<'EOF'
[Unit]
Description=Stop the server when nothing is being built

[Service]
Type=oneshot
ExecStart=/usr/local/bin/basalt-guard
EOF
cat > /etc/systemd/system/basalt-guard.timer <<'EOF'
[Unit]
Description=Check regularly whether something is being built

[Timer]
OnActiveSec=5min
OnUnitInactiveSec=5min

[Install]
WantedBy=timers.target
EOF
# Automatic updates restart services that use an updated library.
mkdir -p /etc/needrestart/conf.d
echo "\$nrconf{override_rc}{qr(^basalt)} = 0;" > /etc/needrestart/conf.d/basalt.conf
# Programs of the build must not use the permission to stop the server.
if command -v iptables > /dev/null; then
    rule=(OUTPUT -d 169.254.169.254 -m owner --uid-owner builder -j REJECT)
    iptables -C "${rule[@]}" 2> /dev/null || iptables -I "${rule[@]}"
fi
systemctl daemon-reload
systemctl enable --now basalt-report.timer basalt-guard.timer
if grep -q ^REPOSITORY= /etc/basalt.conf 2> /dev/null; then
    # Otherwise the old source code would be built until the new one is there.
    systemctl disable basalt-build.service
else
    systemctl enable basalt-build.service
    systemctl start --no-block basalt-build.service
    echo "Ready. Upload basalt.bundle to /root/ to start the build."
fi
