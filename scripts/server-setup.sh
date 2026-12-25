#!/bin/bash
# Turn a new Ubuntu 24.04 server into a build machine. Paste this file as "user data" when
# the server is created, or run it once as root.
#
# It installs the packages and starts a service that waits for /root/basalt.bundle, then
# downloads the sources and builds the kernel and an unsigned userdebug build. Upload with
#   scp basalt.bundle root@<address>:/root/
# or with the upload button of an SSH window in the browser. The file is also found in
# /home/<user>/.
#
# Can run at every start of the server, as the startup scripts of Google Cloud do. A newer
# basalt.bundle replaces the source code at the next start of the service, and all steps run
# again.
#
# Settings in /etc/basalt.conf, all optional (scripts/oracle-start.sh writes them):
#   BASALT_NFS=<address>:/<path>   network storage for the source tree, for servers with a
#                                  small disk. It holds a disk image, because the build needs
#                                  a normal local file system.
#   BASALT_REPORT=<URL>/           status.txt and basalt-logs.tar.gz are uploaded to this URL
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
    libssl-dev m4 nfs-common openssh-client openssl patch python3 repo rsync unzip zip)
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

id builder > /dev/null 2>&1 || useradd --create-home --shell /bin/bash builder
mkdir -p /srv/basalt
# A script that is running keeps its old file this way.
rm -f /usr/local/bin/basalt-{build,status,storage,report}

cat > /usr/local/bin/basalt-storage <<'EOF'
#!/bin/bash
# Started and stopped by basalt-storage.service, prepares /srv/basalt.
set -o errexit -o nounset -o pipefail
readonly BASE=/srv/basalt NFS=/srv/basalt-nfs
[[ ! -e /etc/basalt.conf ]] || source /etc/basalt.conf

if [[ ${1:-} == stop ]]; then
    [[ -n ${BASALT_NFS:-} ]] || exit 0
    umount "$BASE"
    losetup --detach "$(losetup --noheadings --output NAME --associated "$NFS/disk.img")"
    umount "$NFS"
    exit
fi

if [[ -n ${BASALT_NFS:-} ]] && ! mountpoint --quiet "$BASE"; then
    mkdir -p "$NFS"
    echo "$(date -u '+%F %T UTC')  waiting for the network storage" > "$BASE/status"
    until mountpoint --quiet "$NFS" ||
            mount -t nfs -o vers=3,nolock,hard,noatime "$BASALT_NFS" "$NFS"; do
        sleep 10
    done
    # The image is sparse, only the used part is stored.
    if [[ ! -e $NFS/disk.img ]]; then
        truncate -s 800G "$NFS/disk.img.new"
        mkfs.ext4 -q -m 0 "$NFS/disk.img.new"
        mv "$NFS/disk.img.new" "$NFS/disk.img"
    fi
    # Direct I/O keeps the data from being cached twice.
    device=$(losetup --find --show --direct-io=on "$NFS/disk.img")
    mount -o noatime "$device" "$BASE"
fi
mkdir -p "$BASE/steps"
chown builder: "$BASE" "$BASE/steps"
EOF

cat > /usr/local/bin/basalt-report <<'EOF'
#!/bin/bash
# Upload the status and the logs, started by basalt-report.timer.
set -o errexit -o nounset -o pipefail
[[ ! -e /etc/basalt.conf ]] || source /etc/basalt.conf
[[ -n ${BASALT_REPORT:-} ]] || exit 0
readonly DIR=/var/lib/basalt-report LOGS=/root/basalt-logs.tar.gz
mkdir -p "$DIR"
exec 9> "$DIR/lock"
flock 9

upload() { # <file> <name> <type>
    curl --fail --silent --show-error --retry 5 --max-time 1800 --output /dev/null \
        --header "Content-Type: $3" --upload-file "$1" "$BASALT_REPORT$2"
}

if [[ -e $LOGS && ! $DIR/uploaded -nt $LOGS ]]; then
    touch "$DIR/uploading"
    upload "$LOGS" basalt-logs.tar.gz application/gzip
    mv "$DIR/uploading" "$DIR/uploaded"
fi
{ date -u '+Updated %F %T UTC'; basalt-status; } > "$DIR/status.txt"
upload "$DIR/status.txt" status.txt "text/plain; charset=utf-8"
EOF

cat > /usr/local/bin/basalt-build <<'EOF'
#!/bin/bash
# Started by basalt-build.service. "basalt-build retry" starts the service again.
set -o nounset -o pipefail
readonly BASE=/srv/basalt
[[ ${1:-} != retry ]] || { systemctl reset-failed basalt-build; exec systemctl start --no-block basalt-build; }

as_builder() { runuser -u builder -- env HOME=/home/builder "$@"; }
status() { echo "$(date -u '+%F %T UTC')  $*" | tee -a "$BASE/status"; }

finish() { # <message> <exit code>
    status "$1"
    local files=(status) f
    for f in log src/out/error.log src/out/soong.log src/out/verbose.log.gz src/out/build_error; do
        [[ ! -e $BASE/$f ]] || files+=("$f")
    done
    local logs
    logs=$(cat "$BASE/upload-dir")/basalt-logs.tar.gz
    tar -C "$BASE" -czf "$logs" "${files[@]}"
    chown --reference="$(dirname "$logs")" "$logs"
    status "The server costs money until you destroy it. Download $logs first."
    basalt-report || true
    exit "$2"
}

step() { # <name> <attempts> <command>...
    local name=$1 attempts=$2 try
    shift 2
    [[ ! -e $BASE/steps/$name ]] || return 0
    for ((try = 1; try <= attempts; try++)); do
        status "$name: started (attempt $try of $attempts)"
        if as_builder "$@" >> "$BASE/log" 2>&1; then
            touch "$BASE/steps/$name"
            status "$name: finished"
            return 0
        fi
        sleep "${RETRY_DELAY:-60}"
    done
    finish "$name: FAILED" 1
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

step check-host 1 "$BASE/basalt/scripts/check-host.sh" "$BASE/src"
step sync 4 "$BASE/basalt/scripts/sync.sh" "$BASE/src" -j8
step kernel 1 "$BASE/basalt/scripts/build-kernel.sh" "$BASE/src"
# KEEP_GOING collects as many errors as possible in one paid run.
step build 1 env KEEP_GOING=1 "$BASE/basalt/scripts/build.sh" "$BASE/src" userdebug
finish "build finished, unsigned files are in $BASE/src/releases" 0
EOF

cat > /usr/local/bin/basalt-status <<'EOF'
#!/bin/bash
cat /srv/basalt/status 2> /dev/null || echo "not started yet"
echo "---"
tail -n 15 /srv/basalt/log 2> /dev/null | tr '\r' '\n' | tail -n 15 | cut -c1-200
df -h /srv/basalt | tail -n 1
EOF
chmod 755 /usr/local/bin/basalt-{build,status,storage,report}

cat > /etc/systemd/system/basalt-build.service <<'EOF'
[Unit]
Description=Basalt build
Requires=basalt-storage.service
After=basalt-storage.service

[Service]
ExecStart=/usr/local/bin/basalt-build
LimitNOFILE=65536
TimeoutStopSec=30

[Install]
WantedBy=multi-user.target
EOF
cat > /etc/systemd/system/basalt-storage.service <<'EOF'
[Unit]
Description=Storage for the Basalt build
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/basalt-storage
ExecStop=/usr/local/bin/basalt-storage stop
TimeoutStartSec=infinity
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
systemctl daemon-reload
systemctl enable --now basalt-report.timer
systemctl enable basalt-build.service
systemctl start --no-block basalt-build.service
echo "Ready. Upload basalt.bundle to /root/ to start the build."
