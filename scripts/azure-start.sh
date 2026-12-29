#!/bin/bash
# Build on an Azure server with the credit of the free account. Runs in the Cloud Shell and
# needs no other file, the server gets the source code from GitHub.
#
# Usage: bash azure-start.sh            create the server and start the build
#        bash azure-start.sh link       show the addresses of the status and the log again
#        bash azure-start.sh retry      get the newest source code and build again
#        bash azure-start.sh pause      stop the server, only the disk costs credit then
#        bash azure-start.sh delete     delete the server and everything that belongs to it
#
# The free account allows few cores, not every size and not every region. The script reads these
# limits and takes the best server that fits. It refuses to run without the spending limit of
# the free account, because the server would cost real money then.
#
# The server stops itself when the build has ended or failed. For this it gets the permission to
# start and stop itself. Its disk still costs a little credit then.
#
# Nobody can connect to the server: it accepts nothing from the internet and only sends its
# status and log to a storage account. Whoever knows the address can read these two files.

set -o errexit -o nounset -o pipefail
readonly GROUP=basalt
readonly REPOSITORY=${BASALT_REPOSITORY:-https://github.com/Cordura1945/basalt}
readonly BRANCH=${BASALT_BRANCH:-claude/azure-server}   # until the default branch has this file
# These are tried first, then all others that the account can see.
read -ra REGIONS <<< "${BASALT_REGIONS:-swedencentral spaincentral westeurope eastus germanywestcentral northeurope francecentral polandcentral italynorth}"

WORK=$(mktemp -d)
fail() {
    echo
    echo "FEHLER: $* Bitte ein Foto von diesem Fenster schicken."
    REPORTED=1
    exit 1
}
finish() {
    local code=$?
    rm -rf "$WORK"
    [[ $code -eq 0 || -n ${REPORTED:-} ]] || echo "FEHLER: Ein Schritt hat nicht geklappt. Bitte ein Foto von diesem Fenster schicken."
}
trap finish EXIT

# Error messages without the warnings of the command line tool.
azure() { az "$@" --only-show-errors; }
find_server() { azure vm list --resource-group "$GROUP" --query '[0].name' --output tsv 2> /dev/null || true; }

check_account() { # <command>
    local policy
    ACCOUNT=$(azure account show --query id --output tsv) || fail "Das Konto wurde nicht erkannt."
    # Only starting the server can cost money. Stopping and deleting must always work.
    if [[ $1 == start || $1 == retry ]]; then
        policy=$(azure rest --method get --query 'subscriptionPolicies.spendingLimit' --output tsv \
            --url "https://management.azure.com/subscriptions/$ACCOUNT?api-version=2022-12-01")
        if [[ $policy != On && -z ${BASALT_ALLOW_COSTS:-} ]]; then
            fail "Dieses Konto hat kein Ausgabenlimit (${policy:-unbekannt}). Der Server könnte echtes Geld kosten, deshalb passiert hier nichts."
        fi
    fi
    # Names of storage accounts are unique in the whole world.
    STORAGE=basalt$(printf %s "$ACCOUNT" | sha256sum | cut -c1-16)
}

storage_key() {
    azure storage account keys list --resource-group "$GROUP" --account-name "$STORAGE" \
        --query '[0].value' --output tsv
}

access_token() { # <permissions>
    azure storage container generate-sas --account-name "$STORAGE" --account-key "$KEY" \
        --name basalt --permissions "$1" --https-only --expiry "$(date -u -d '+60 days' '+%Y-%m-%dT%H:%MZ')" \
        --output tsv
}

show_links() {
    local token
    KEY=$(storage_key) || fail "Es gibt noch keine Adressen."
    token=$(access_token r)
    echo "Stand (geht auch am Handy):"
    echo "https://$STORAGE.blob.core.windows.net/basalt/status.txt?$token"
    echo
    echo "Protokoll, wenn der Build endet:"
    echo "https://$STORAGE.blob.core.windows.net/basalt/basalt-logs.tar.gz?$token"
}

create_storage() {
    local region
    if ! azure storage account show --resource-group "$GROUP" --name "$STORAGE" > /dev/null 2>&1; then
        for region in "${REGIONS[@]}"; do
            azure group create --name "$GROUP" --location "$region" > /dev/null 2> "$WORK/error" ||
                grep -q InvalidResourceGroupLocation "$WORK/error" || continue
            ! azure storage account create --resource-group "$GROUP" --name "$STORAGE" \
                --location "$region" --sku Standard_LRS --kind StorageV2 --https-only true \
                --min-tls-version TLS1_2 --allow-blob-public-access false \
                --allow-shared-key-access true > /dev/null 2> "$WORK/error" || break
        done
    fi
    KEY=$(storage_key) || { cat "$WORK/error"; fail "Die Ablage wurde nicht angelegt."; }
    azure storage container create --account-name "$STORAGE" --account-key "$KEY" --name basalt > /dev/null
}

write_user_data() {
    cat > "$WORK/user-data" <<EOF
#!/bin/bash
# Runs once. The part below runs at every start of the server.
umask 077
cat > /etc/basalt.conf <<'CONF'
BASALT_REPORT='https://$STORAGE.blob.core.windows.net/basalt/'
BASALT_REPORT_QUERY='?$(access_token cw)'
BASALT_REPORT_HEADER='x-ms-blob-type: BlockBlob'
REPOSITORY='$REPOSITORY'
BRANCH='$BRANCH'
CONF
umask 022
EOF
    cat >> "$WORK/user-data" <<'EOF'
cat > /var/lib/cloud/scripts/per-boot/basalt.sh <<'SCRIPT'
#!/bin/bash
# Get the newest source code from GitHub and start the build.
set -o errexit -o nounset -o pipefail
source /etc/basalt.conf
export DEBIAN_FRONTEND=noninteractive HOME=/root
log=/var/log/basalt-setup.log
exec > "$log" 2>&1
report() {
    { echo "$(date -u '+%F %T UTC')  $1"; echo ---; tail -n 20 "$log"; } > /run/basalt-status.txt
    curl --silent --show-error --retry 5 --header 'Content-Type: text/plain; charset=utf-8' \
        --header "$BASALT_REPORT_HEADER" --upload-file /run/basalt-status.txt \
        "${BASALT_REPORT}status.txt$BASALT_REPORT_QUERY" || true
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
git cat-file -e HEAD:scripts/azure-start.sh || git checkout --quiet "$BRANCH"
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

# Print the sizes that the account can use in a region, best first:
# "<size> <cores> <GB> <disk controller>".
# The first line is a comment with the limit.
usable_sizes() { # <region>
    azure vm list-usage --location "$1" --output json > "$WORK/usage" 2> "$WORK/error" &&
        azure vm list-skus --location "$1" --resource-type virtualMachines --all --output json \
            > "$WORK/skus" 2> "$WORK/error" || return 1
    python3 - "$WORK/usage" "$WORK/skus" <<'EOF'
import json, re, sys

usage = {u["name"]["value"].lower(): int(u["limit"]) - int(u["currentValue"]) for u in json.load(open(sys.argv[1]))}
total = usage.get("cores", 0)
sizes = []
blocked = 0
for sku in json.load(open(sys.argv[2])):
    # General purpose and memory optimized sizes for normal disks. Others are much more expensive.
    if not re.fullmatch(r"Standard_[DE]\d+(-\d+)?a?d?s_v[3-9]", sku["name"]):
        continue
    have = {c["name"]: c["value"] for c in sku.get("capabilities") or []}
    cores = int(have.get("vCPUsAvailable") or have.get("vCPUs") or 0)
    memory = float(have.get("MemoryGB") or 0)
    if (not 4 <= cores <= 8 or not 32 <= memory <= 64 or have.get("PremiumIO") != "True"
            or have.get("CpuArchitectureType", "x64") != "x64"
            or "V2" not in have.get("HyperVGenerations", "V2")):
        continue
    if sku.get("restrictions") and any(r.get("type") == "Location" for r in sku["restrictions"]):
        blocked += 1
        continue
    if cores > total or cores > usage.get(sku["family"].lower(), 0):
        blocked += 1
        continue
    amd = re.search(r"\da", sku["name"]) is not None
    sizes.append((-cores, -memory, not amd, "d" in sku["name"].split("_")[1], -int(sku["name"][-1]), sku["name"],
                  "SCSI" if "SCSI" in have.get("DiskControllerTypes", "SCSI") else "NVMe"))
print(f"# {total} Kerne frei, {len(sizes)} passende Größen, {blocked} gesperrt")
for cores, memory, *_, name, controller in sorted(sizes):
    print(name, -cores, int(-memory), controller)
EOF
}

create_network() { # <region>
    local name=basalt-$1
    azure network nsg create --resource-group "$GROUP" --name "$name" --location "$1" > /dev/null
    azure network vnet create --resource-group "$GROUP" --name "$name" --location "$1" \
        --address-prefixes 10.0.0.0/24 --subnet-name basalt --subnet-prefixes 10.0.0.0/24 \
        --network-security-group "$name" > /dev/null
    azure network public-ip create --resource-group "$GROUP" --name "$name" --location "$1" \
        --sku Standard > /dev/null
    azure network nic create --resource-group "$GROUP" --name "$name" --location "$1" \
        --vnet-name "$name" --subnet basalt --network-security-group "$name" \
        --public-ip-address "$name" > /dev/null
}

# The address costs credit, also without a server.
delete_network() { # <region>
    azure network nic delete --resource-group "$GROUP" --name "basalt-$1" || true
    azure network public-ip delete --resource-group "$GROUP" --name "basalt-$1" || true
}

# Request the server. "az vm create" hides the reason of a refusal (azure-cli issue 34083).
request_server() { # <region> <size> <disk controller>
    python3 - "$1" "$2" "$3" "$WORK" "/subscriptions/$ACCOUNT/resourceGroups/$GROUP" > "$WORK/request" <<'EOF'
import base64, json, sys

region, size, controller, work, group = sys.argv[1:]
print(json.dumps({"location": region, "properties": {
    "hardwareProfile": {"vmSize": size},
    "storageProfile": {
        "imageReference": {"publisher": "Canonical", "offer": "ubuntu-24_04-lts", "sku": "server", "version": "latest"},
        **({"diskControllerType": controller} if controller != "SCSI" else {}),
        "osDisk": {"createOption": "FromImage", "diskSizeGB": 512, "caching": "ReadWrite",
                   "managedDisk": {"storageAccountType": "Premium_LRS"}, "deleteOption": "Delete"}},
    # A name and a key are required, but the server accepts no connections.
    "osProfile": {"computerName": "basalt", "adminUsername": "basaltadmin",
                  "customData": base64.b64encode(open(work + "/user-data", "rb").read()).decode(),
                  "linuxConfiguration": {"disablePasswordAuthentication": True, "ssh": {"publicKeys": [
                      {"path": "/home/basaltadmin/.ssh/authorized_keys", "keyData": open(work + "/key.pub").read().strip()}]}}},
    "networkProfile": {"networkInterfaces": [
        {"id": f"{group}/providers/Microsoft.Network/networkInterfaces/basalt-{region}",
         "properties": {"primary": True, "deleteOption": "Delete"}}]}}}))
EOF
    azure rest --method put --body "@$WORK/request" \
        --url "https://management.azure.com/subscriptions/$ACCOUNT/resourceGroups/$GROUP/providers/Microsoft.Compute/virtualMachines/basalt-$1?api-version=2024-07-01" \
        > /dev/null 2> "$WORK/error" || return 1

    # Azure looks for a free machine only now.
    local state
    for ((i = 0; i < 90; i++)); do
        state=$(azure vm show --resource-group "$GROUP" --name "basalt-$1" --query provisioningState --output tsv) || state=
        case $state in
        Succeeded) return 0 ;;
        Failed | Canceled)
            azure vm get-instance-view --resource-group "$GROUP" --name "basalt-$1" --output json \
                --query 'instanceView.statuses[0].{code: code, message: message}' > "$WORK/error" 2>&1 || true
            azure vm delete --resource-group "$GROUP" --name "basalt-$1" --yes
            return 1
            ;;
        esac
        sleep "${POLL_DELAY:-10}"
    done
    fail "Der Server startet nicht."
}

allow_stop() { # <server>
    local identity server
    identity=$(azure vm identity assign --resource-group "$GROUP" --name "$1" \
        --query systemAssignedIdentity --output tsv) &&
        server=$(azure vm show --resource-group "$GROUP" --name "$1" --query id --output tsv) || return 1
    # Azure needs some time until it knows a new identity.
    for ((i = 0; i < 6; i++)); do
        ! azure role assignment create --assignee-object-id "$identity" \
            --assignee-principal-type ServicePrincipal --scope "$server" \
            --role "Desktop Virtualization Power On Off Contributor" > /dev/null 2> "$WORK/error" || return 0
        sleep "${POLL_DELAY:-10}"
    done
    cat "$WORK/error"
    return 1
}

# Wait until the server downloads the sources of Android. All checks have passed then.
# RESULT is the message for the end.
wait_for_build() { # <time of the start, UTC>
    local url line='' failed=0 finished=0 i
    RESULT="FERTIG. Der Server baut jetzt allein weiter, das Fenster kann zu."
    KEY=$(storage_key)
    url="${BASALT_STATUS_URL:-https://$STORAGE.blob.core.windows.net/basalt/status.txt?$(access_token r)}"
    echo "Warten, bis der Build wirklich läuft (meistens 5 bis 10 Minuten, bitte offen lassen)"
    for ((i = 0; i < 40; i++)); do
        sleep "${POLL_DELAY:-30}"
        # Servers from before 29 December 2026 report their setup in two lines, the time comes first.
        # The notes about the costs and about stopping follow after every end, good or bad.
        line=$(curl --silent --fail --max-time 20 "$url" |
            sed -E '/^---$/,$d; /^[0-9-]+ [0-9:]+ UTC$/ { N; s/\n/  /; }' |
            grep -E '^[0-9-]+ [0-9:]+ UTC' |
            grep -vE 'UTC  (The server costs money until|nothing to do, stopping)' | tail -n 1) || line=
        [[ ${line:0:19} > $1 ]] || continue
        case $line in
        *"setup: FAILED"*)
            # The setup starts again with the server, so this isn't from an earlier attempt.
            fail "Die Einrichtung des Servers hat nicht geklappt."
            ;;
        *FAILED* | *"costs money"* | *"waiting up to"*)
            # At first, the server can report the end of an earlier attempt.
            failed=$((failed + 1))
            [[ $failed -lt 12 ]] || fail "Der Build ist abgebrochen."
            ;;
        *"sync: started"* | *"sync: finished"* | *"kernel: "* | *"build: started"*)
            echo "Der Build läuft: $line"
            return 0
            ;;
        *"export: started"*)
            RESULT="FERTIG. Der Build war schon fertig, seine Dateien werden gerade hochgeladen (export)."
            return 0
            ;;
        *"build finished"*)
            # Nothing was left to do. As above, this can be the end of an earlier attempt.
            finished=$((finished + 1))
            [[ $finished -ge 12 ]] || continue
            RESULT="FERTIG. Der Build war schon fertig, es gab nichts mehr zu bauen."
            return 0
            ;;
        *) failed=0 finished=0 ;;
        esac
    done
    echo "Letzte Meldung: ${line:-keine}"
    fail "Der Server hat den Build noch nicht begonnen."
}

create_server() {
    local region size cores memory controller reason unknown=0 network constrained=1
    ssh-keygen -q -t rsa -b 3072 -N '' -C basalt -f "$WORK/key"
    if [[ -z ${BASALT_REGIONS:-} ]]; then
        for region in $(azure account list-locations --output tsv \
            --query "[?metadata.regionType=='Physical'].name"); do
            [[ " ${REGIONS[*]} " == *" $region "* ]] || REGIONS+=("$region")
        done
    fi
    for region in "${REGIONS[@]}"; do
        if ! usable_sizes "$region" > "$WORK/sizes"; then
            echo "     $region: keine Auskunft"
            continue
        fi
        echo "     $region: $(sed -n '1s/^# //p' "$WORK/sizes")"
        network=
        while read -r size cores memory controller <&3; do
            [[ $size != *-* || -n $constrained ]] || continue
            if [[ -z $network ]]; then
                create_network "$region" 2> "$WORK/error" || { echo "       kein Netzwerk: $(tr '\n' ' ' < "$WORK/error" | cut -c1-200)"; break; }
                network=1
            fi
            printf '       %s, %s Kerne, %s GB: ' "${size#Standard_}" "$cores" "$memory"
            if request_server "$region" "$size" "$controller"; then
                echo "angelegt"
                return 0
            fi
            reason=$(grep -oE '"code": *"[^"]+"' "$WORK/error" | tail -n 1 | cut -d'"' -f4) || true
            echo "${reason:-unbekannter Fehler}"
            case $reason in
            *SkuNotAvailable* | *AllocationFailed* | *OverconstrainedAllocation* | *NotAvailableForSubscription* | *NotAvailableForResourceType*) ;;
            *Quota* | OperationNotAllowed)
                # All cores of a size like E8-4 can count, not only the four that are usable.
                [[ $size != *-* ]] || constrained=
                grep -oE '"message": *"[^"]+"' "$WORK/error" | tail -n 1 | cut -c1-400 || true
                ;;
            *DisallowedBy*) break ;;
            *)
                cut -c1-1500 "$WORK/error"
                unknown=$((unknown + 1))
                [[ $unknown -lt 3 ]] || { delete_network "$region"; fail "Der Server wurde nicht angelegt."; }
                ;;
            esac
        done 3< <(grep -v '^#' "$WORK/sizes")
        [[ -z $network ]] || delete_network "$region"
    done
    fail "Das Konto bekommt in keiner Region einen passenden Server."
}

case ${1:-start} in
start | link | retry | pause | delete) ;;
*)
    REPORTED=1
    echo "Unbekannt: $1 (möglich: link, retry, pause, delete)"
    exit 1
    ;;
esac
command -v az > /dev/null || fail "Das hier ist nicht die Cloud Shell von Azure."
check_account "${1:-start}"

readonly CANNOT_STOP="ACHTUNG: Der Server kann sich NICHT selbst anhalten. Bitte nach dem Build anhalten mit: bash azure-start.sh pause"
ending="Am Ende oder bei einem Fehler hält er sich selbst an."
case ${1:-start} in
start)
    server=$(find_server)
    if [[ -n $server ]]; then
        echo "Der Server ist schon vorhanden. Neu bauen geht mit: retry"
    else
        echo "1/3  Azure-Dienste einschalten (dauert beim ersten Mal ein paar Minuten)"
        for provider in Microsoft.Storage Microsoft.Network Microsoft.Compute; do
            azure provider register --namespace "$provider" --wait
        done
        echo "2/3  Ablage für Stand und Protokoll anlegen"
        create_storage
        write_user_data
        echo "3/3  Passenden Server suchen und anlegen (bis zu 20 Minuten)"
        begin=$(date -u '+%F %T')
        create_server
        allow_stop "$(find_server)" || ending=$CANNOT_STOP
        wait_for_build "$begin"
        echo
        echo "$RESULT"
        echo "$ending"
        echo "Diese Adressen bitte aufheben:"
    fi
    echo
    show_links
    ;;
link)
    show_links
    ;;
retry | pause)
    server=$(find_server)
    [[ -n $server ]] || fail "Es gibt keinen Server."
    if [[ $1 == pause ]]; then
        azure vm deallocate --resource-group "$GROUP" --name "$server"
        echo "FERTIG. Der Server ist angehalten. Weiter geht es mit: retry"
    else
        allow_stop "$server" || ending=$CANNOT_STOP
        begin=$(date -u '+%F %T')
        state=$(azure vm show --show-details --resource-group "$GROUP" --name "$server" \
            --query powerState --output tsv)
        if [[ $state == "VM running" ]]; then
            azure vm restart --resource-group "$GROUP" --name "$server"
        else
            azure vm start --resource-group "$GROUP" --name "$server"
        fi
        echo "Der Server startet neu und holt den neuesten Quellcode."
        wait_for_build "$begin"
        echo
        echo "$RESULT"
        echo "$ending"
        echo
        show_links
    fi
    ;;
delete)
    read -rp "Server und alle Dateien, auch hochgeladene fertige Builds, endgültig löschen? Zum Bestätigen LOESCHEN eingeben: " answer
    [[ $answer == LOESCHEN ]] || { echo "Nichts gelöscht."; exit 0; }
    echo "Wird gelöscht, das dauert ein paar Minuten"
    azure group delete --name "$GROUP" --yes
    echo "FERTIG. Alles gelöscht."
    ;;
esac
