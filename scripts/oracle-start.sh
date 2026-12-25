#!/bin/bash
# Build on an Oracle Cloud server with the credit of the free trial. Runs in the Cloud Shell
# of the home region and needs no other file, the server gets the source code from GitHub.
#
# Usage: bash oracle-start.sh            create the server and start the build
#        bash oracle-start.sh link       show the addresses of the status and the log again
#        bash oracle-start.sh retry      get the newest source code and build again
#        bash oracle-start.sh delete     delete the server and everything that belongs to it
#
# The trial allows 6 cores and only 200 GB of disks per availability domain, so the source tree
# is on network storage (File Storage), which has no such limit. Nobody can connect to the
# server: it accepts nothing from the internet and only sends its status and log to a storage
# bucket. Whoever knows the address of the bucket can read these two files.

set -o errexit -o nounset -o pipefail
readonly NAME=basalt
readonly REPOSITORY=${BASALT_REPOSITORY:-https://github.com/Cordura1945/basalt}
readonly BRANCH=${BASALT_BRANCH:-claude/oracle-server}   # until the default branch has this file
readonly STORAGE_IP=10.0.0.10 SERVER_IP=10.0.0.20
readonly STATE=$HOME/.basalt
# shape, limit for cores, limit for memory, largest useful memory in GB
readonly SHAPES=(
    "VM.Standard.E5.Flex standard-e5-core-count standard-e5-memory-count 72"
    "VM.Standard.E4.Flex standard-e4-core-count standard-e4-memory-count 96"
    "VM.Standard3.Flex standard3-core-count standard3-memory-count 96"
    "VM.Standard.E3.Flex standard-e3-core-ad-count standard-e3-memory-count 96"
)

fail() {
    echo
    echo "FEHLER: $* Bitte ein Foto von diesem Fenster schicken."
    trap - EXIT
    exit 1
}
trap '[[ $? -eq 0 ]] || fail "Ein Schritt hat nicht geklappt."' EXIT

command -v oci > /dev/null || fail "Das hier ist nicht die Cloud Shell von Oracle."
TENANCY=${OCI_TENANCY:-$(sed -n 's/^tenancy *= *//p' "${OCI_CLI_CONFIG_FILE:-/etc/oci/config}" | head -n 1)}
[[ -n $TENANCY ]] || fail "Das Konto wurde nicht erkannt."

# Print one value of the answer, nothing if there is none.
get() { # <query> <command>...
    local value
    value=$(oci "${@:2}" --query "$1" --raw-output 2> "$STATE/error") || { cat "$STATE/error" >&2; return 1; }
    [[ $value == null ]] || echo "$value"
}
# Print the ID of the resource called basalt, nothing if there is none.
find_id() { # <command>...
    get "data[?\"display-name\"=='$NAME' && \"lifecycle-state\"!='TERMINATED' && \"lifecycle-state\"!='TERMINATING' && \"lifecycle-state\"!='DELETED' && \"lifecycle-state\"!='DELETING'].id | [0]" \
        "$@" --compartment-id "$TENANCY" --all
}
find_server() { find_id compute instance list; }

show_links() {
    [[ -s $STATE/read ]] || fail "Es gibt noch keine Adressen."
    echo "Stand (geht auch am Handy):  $(cat "$STATE/read")status.txt"
    echo "Protokoll, wenn der Build endet:  $(cat "$STATE/read")basalt-logs.tar.gz"
}

create_network() {
    local vcn gateway table list
    vcn=$(find_id network vcn list)
    [[ -n $vcn ]] || vcn=$(get data.id network vcn create --compartment-id "$TENANCY" \
        --display-name "$NAME" --cidr-block 10.0.0.0/24 --wait-for-state AVAILABLE)
    gateway=$(find_id network internet-gateway list --vcn-id "$vcn")
    [[ -n $gateway ]] || gateway=$(get data.id network internet-gateway create \
        --compartment-id "$TENANCY" --vcn-id "$vcn" --is-enabled true --display-name "$NAME" \
        --wait-for-state AVAILABLE)
    table=$(get 'data."default-route-table-id"' network vcn get --vcn-id "$vcn")
    list=$(get 'data."default-security-list-id"' network vcn get --vcn-id "$vcn")
    get data.id network route-table update --rt-id "$table" --force --route-rules \
        '[{"destination": "0.0.0.0/0", "destinationType": "CIDR_BLOCK", "networkEntityId": "'"$gateway"'"}]' > /dev/null
    # By default everybody can reach the SSH port. Allow only connections inside the network.
    get data.id network security-list update --security-list-id "$list" --force \
        --ingress-security-rules '[{"source": "10.0.0.0/24", "protocol": "all"}]' \
        --egress-security-rules '[{"destination": "0.0.0.0/0", "protocol": "all"}]' > /dev/null
    SUBNET=$(find_id network subnet list --vcn-id "$vcn")
    [[ -n $SUBNET ]] || SUBNET=$(get data.id network subnet create --compartment-id "$TENANCY" \
        --vcn-id "$vcn" --display-name "$NAME" --cidr-block 10.0.0.0/24 --wait-for-state AVAILABLE)
}

create_bucket() {
    local expires type file
    [[ ! -s $STATE/read || ! -s $STATE/write ]] || return 0
    [[ -n $(get data.name os bucket get --name "$NAME" 2> /dev/null || true) ]] ||
        get data.name os bucket create --compartment-id "$TENANCY" --name "$NAME" > /dev/null
    expires=$(date -u -d '+60 days' '+%Y-%m-%dT%H:%M:%SZ')
    for type in AnyObjectRead:read AnyObjectWrite:write; do
        file=${type#*:}
        get 'data."access-uri"' os preauth-request create --bucket-name "$NAME" --name "$NAME-$file" \
            --access-type "${type%:*}" --time-expires "$expires" > "$STATE/uri"
        echo "https://objectstorage.$OCI_REGION.oraclecloud.com$(cat "$STATE/uri")" > "$STATE/$file"
        rm "$STATE/uri"
    done
}

write_user_data() {
    cat > "$STATE/user-data" <<EOF
#!/bin/bash
# Runs once. The part below runs at every start of the server.
umask 077
cat > /etc/basalt.conf <<'CONF'
BASALT_NFS=$STORAGE_IP:/$NAME
BASALT_REPORT=$(cat "$STATE/write")
REPOSITORY=$REPOSITORY
BRANCH=$BRANCH
CONF
umask 022
EOF
    cat >> "$STATE/user-data" <<'EOF'
cat > /var/lib/cloud/scripts/per-boot/basalt.sh <<'SCRIPT'
#!/bin/bash
# Get the newest source code from GitHub and start the build.
set -o errexit -o nounset -o pipefail
source /etc/basalt.conf
export DEBIAN_FRONTEND=noninteractive HOME=/root
log=/var/log/basalt-setup.log
exec > "$log" 2>&1
report() {
    { date -u '+%F %T UTC'; echo "$1"; tail -n 20 "$log"; } > /run/basalt-status.txt
    curl --silent --show-error --retry 5 --header 'Content-Type: text/plain; charset=utf-8' \
        --upload-file /run/basalt-status.txt "${BASALT_REPORT}status.txt" || true
}
trap 'report "setup: FAILED"' ERR
report "setup: started"
for try in 1 2 3 4 5; do
    apt-get -o DPkg::Lock::Timeout=300 update &&
        apt-get -o DPkg::Lock::Timeout=300 install -y git && break
    sleep 20
done
rm -rf /opt/basalt
for try in 1 2 3 4 5; do
    git clone --quiet "$REPOSITORY" /opt/basalt && break
    sleep 20
done
cd /opt/basalt
git cat-file -e HEAD:scripts/oracle-start.sh || git checkout --quiet "$BRANCH"
git checkout --quiet -B build
git bundle create /root/basalt.bundle.new HEAD build
mv /root/basalt.bundle.new /root/basalt.bundle
bash scripts/server-setup.sh
systemctl restart --no-block basalt-build.service
SCRIPT
chmod 700 /var/lib/cloud/scripts/per-boot/basalt.sh
exec /var/lib/cloud/scripts/per-boot/basalt.sh
EOF
}

# Free cores or memory according to the limits of the account.
available() { # <limit> <availability domain> <value if unknown>
    local value
    value=$(get data.available limits resource-availability get --service-name compute \
        --limit-name "$1" --availability-domain "$2" --compartment-id "$TENANCY" 2> /dev/null) || true
    echo "${value:-$3}"
}

wait_for_server() { # <instance>
    local state
    for ((i = 0; i < 60; i++)); do
        state=$(get 'data."lifecycle-state"' compute instance get --instance-id "$1") || state=
        case $state in
        RUNNING) return 0 ;;
        TERMINATING | TERMINATED) return 1 ;;
        esac
        sleep "${POLL_DELAY:-10}"
    done
    fail "Der Server startet nicht."
}

# Try all shapes in all availability domains. Sets CAPACITY=1 if a server was only refused
# because Oracle has no free machine at the moment.
create_server() {
    local entry shape core_limit memory_limit most cores memory image domain id
    CAPACITY=
    for entry in "${SHAPES[@]}"; do
        read -r shape core_limit memory_limit most <<< "$entry"
        image=$(get 'data[0].id' compute image list --compartment-id "$TENANCY" --shape "$shape" \
            --operating-system "Canonical Ubuntu" --operating-system-version 24.04 \
            --sort-by TIMECREATED --sort-order DESC) || continue
        [[ -n $image ]] || continue
        for domain in "${DOMAINS[@]}"; do
            cores=$(available "$core_limit" "$domain" 6)
            memory=$(available "$memory_limit" "$domain" "$most")
            [[ $cores -le 6 ]] || cores=6
            [[ $memory -le $most ]] || memory=$most
            [[ $memory -le $((cores * 16)) ]] || memory=$((cores * 16))
            if [[ $cores -lt 4 || $memory -lt 32 ]]; then
                echo "     $shape in $domain: im Konto nicht erlaubt ($cores Kerne, $memory GB)"
                continue
            fi
            echo "     $shape mit $cores Kernen und $memory GB in $domain"
            if id=$(oci --no-retry compute instance launch --compartment-id "$TENANCY" \
                --display-name "$NAME" --availability-domain "$domain" --shape "$shape" \
                --shape-config "{\"ocpus\": $cores, \"memoryInGBs\": $memory}" --image-id "$image" \
                --boot-volume-size-in-gbs 150 --subnet-id "$SUBNET" --assign-public-ip true \
                --private-ip "$SERVER_IP" --user-data-file "$STATE/user-data" \
                --query data.id --raw-output 2> "$STATE/error"); then
                wait_for_server "$id" && return 0
                CAPACITY=1
                echo "     der Server ist nicht gestartet"
                continue
            fi
            if grep -qi "out of.*capacity" "$STATE/error"; then
                CAPACITY=1
                echo "     dort ist gerade kein Rechner frei"
            elif grep -qE "LimitExceeded|QuotaExceeded|NotAuthorizedOrNotFound" "$STATE/error"; then
                grep -E '"(code|message)"' "$STATE/error" || true
            else
                cat "$STATE/error"
                fail "Der Server wurde nicht angelegt."
            fi
        done
    done
    return 1
}

create_storage() { # <availability domain>
    local target system exports export_id
    system=$(find_id fs file-system list --availability-domain "$1")
    [[ -n $system ]] || system=$(get data.id fs file-system create --compartment-id "$TENANCY" \
        --availability-domain "$1" --display-name "$NAME" --wait-for-state ACTIVE)
    target=$(find_id fs mount-target list --availability-domain "$1")
    [[ -n $target ]] || target=$(get data.id fs mount-target create --compartment-id "$TENANCY" \
        --availability-domain "$1" --display-name "$NAME" --subnet-id "$SUBNET" \
        --ip-address "$STORAGE_IP" --wait-for-state ACTIVE)
    exports=$(get 'data."export-set-id"' fs mount-target get --mount-target-id "$target")
    export_id=$(get "data[?\"lifecycle-state\"=='ACTIVE'].id | [0]" fs export list \
        --export-set-id "$exports" --all)
    [[ -n $export_id ]] || get data.id fs export create --export-set-id "$exports" \
        --file-system-id "$system" --path "/$NAME" --wait-for-state ACTIVE > /dev/null
}

delete_all() {
    local server vcn domain id exports export_id table
    server=$(find_server)
    if [[ -n $server ]]; then
        echo "Server löschen (dauert ein paar Minuten)"
        oci compute instance terminate --instance-id "$server" --preserve-boot-volume false \
            --force > /dev/null
        until [[ -z $(find_server) &&
                $(get 'data."lifecycle-state"' compute instance get --instance-id "$server") != TERMINATING ]]; do
            sleep "${POLL_DELAY:-10}"
        done
    fi
    echo "Speicher löschen"
    for domain in "${DOMAINS[@]}"; do
        id=$(find_id fs mount-target list --availability-domain "$domain")
        if [[ -n $id ]]; then
            exports=$(get 'data."export-set-id"' fs mount-target get --mount-target-id "$id")
            export_id=$(get "data[?\"lifecycle-state\"=='ACTIVE'].id | [0]" fs export list \
                --export-set-id "$exports" --all)
            [[ -z $export_id ]] || oci fs export delete --export-id "$export_id" --force \
                --wait-for-state DELETED > /dev/null
            oci fs mount-target delete --mount-target-id "$id" --force --wait-for-state DELETED > /dev/null
        fi
        id=$(find_id fs file-system list --availability-domain "$domain")
        [[ -z $id ]] || oci fs file-system delete --file-system-id "$id" --force \
            --wait-for-state DELETED > /dev/null
    done
    if [[ -n $(get data.name os bucket get --name "$NAME" 2> /dev/null || true) ]]; then
        oci os bucket delete --name "$NAME" --empty --force > "$STATE/error" ||
            { cat "$STATE/error"; fail "Die Ablage wurde nicht gelöscht."; }
    fi
    vcn=$(find_id network vcn list)
    if [[ -n $vcn ]]; then
        echo "Netzwerk löschen"
        id=$(find_id network subnet list --vcn-id "$vcn")
        [[ -z $id ]] || oci network subnet delete --subnet-id "$id" --force \
            --wait-for-state TERMINATED > /dev/null
        table=$(get 'data."default-route-table-id"' network vcn get --vcn-id "$vcn")
        oci network route-table update --rt-id "$table" --route-rules '[]' --force > /dev/null
        id=$(find_id network internet-gateway list --vcn-id "$vcn")
        [[ -z $id ]] || oci network internet-gateway delete --ig-id "$id" --force \
            --wait-for-state TERMINATED > /dev/null
        oci network vcn delete --vcn-id "$vcn" --force --wait-for-state TERMINATED > /dev/null
    fi
    rm -rf "$STATE"
}

mkdir -p "$STATE"
chmod 700 "$STATE"
case ${1:-start} in
start | delete)
    # shellcheck disable=SC2016
    mapfile -t DOMAINS < <(oci iam availability-domain list --compartment-id "$TENANCY" \
        --query 'data[].name | join(`\n`, @)' --raw-output)
    [[ ${#DOMAINS[@]} -gt 0 && -n ${DOMAINS[0]} ]] || fail "Oracle antwortet nicht."
    ;;
esac

case ${1:-start} in
start)
    echo "1/4  Netzwerk anlegen"
    create_network
    echo "2/4  Ablage für Stand und Protokoll anlegen"
    create_bucket
    write_user_data
    echo "3/4  Server anlegen"
    if [[ -n $(find_server) ]]; then
        echo "     ist schon vorhanden"
    else
        for ((round = 1; ; round++)); do
            ! create_server || break
            [[ -n $CAPACITY ]] || fail "Das Konto erlaubt keinen passenden Server."
            [[ $round -lt 8 ]] || fail "Oracle hat gerade keinen Rechner frei. Später noch einmal versuchen."
            echo "     Neuer Versuch in 5 Minuten, das Fenster bitte offen lassen ($round von 8)"
            sleep "${RETRY_DELAY:-300}"
        done
    fi
    echo "4/4  Speicher anlegen"
    create_storage "$(get 'data."availability-domain"' compute instance get --instance-id "$(find_server)")"
    echo
    echo "FERTIG. Der Server baut jetzt allein weiter, das Fenster kann zu."
    echo "In etwa 10 Minuten gibt es den ersten Stand. Diese Adressen bitte aufheben:"
    show_links
    ;;
link)
    show_links
    ;;
retry)
    server=$(find_server)
    [[ -n $server ]] || fail "Es gibt keinen Server."
    oci compute instance action --instance-id "$server" --action SOFTRESET > /dev/null
    echo "FERTIG. Der Server startet neu, holt den neuesten Quellcode und baut weiter."
    ;;
delete)
    read -rp "Server und alle Dateien darauf endgültig löschen? Zum Bestätigen LOESCHEN eingeben: " answer
    [[ $answer == LOESCHEN ]] || { echo "Nichts gelöscht."; exit 0; }
    delete_all
    echo "FERTIG. Alles gelöscht."
    ;;
*)
    echo "Unbekannt: $1 (möglich: link, retry, delete)"
    trap - EXIT
    exit 1
    ;;
esac
