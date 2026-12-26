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
# Nobody can connect to the server: it accepts nothing from the internet and only sends its
# status and log to a storage account. Whoever knows the address can read these two files.

set -o errexit -o nounset -o pipefail
readonly GROUP=basalt
readonly REPOSITORY=${BASALT_REPOSITORY:-https://github.com/Cordura1945/basalt}
readonly BRANCH=${BASALT_BRANCH:-claude/azure-server}   # until the default branch has this file
read -ra REGIONS <<< "${BASALT_REGIONS:-germanywestcentral swedencentral westeurope northeurope francecentral polandcentral italynorth spaincentral norwayeast switzerlandnorth uksouth eastus2 eastus centralus northcentralus westus3 westus2 canadacentral}"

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

check_account() {
    local policy
    ACCOUNT=$(azure account show --query id --output tsv) || fail "Das Konto wurde nicht erkannt."
    policy=$(azure rest --method get --query 'subscriptionPolicies.spendingLimit' --output tsv \
        --url "https://management.azure.com/subscriptions/$ACCOUNT?api-version=2022-12-01")
    if [[ $policy != On && -z ${BASALT_ALLOW_COSTS:-} ]]; then
        fail "Dieses Konto hat kein Ausgabenlimit (${policy:-unbekannt}). Der Server könnte echtes Geld kosten, deshalb passiert hier nichts."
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
    { date -u '+%F %T UTC'; echo "$1"; tail -n 20 "$log"; } > /run/basalt-status.txt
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

# Print the sizes that the account can use in a region, best first: "<size> <cores> <GB>".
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
            or "SCSI" not in have.get("DiskControllerTypes", "SCSI")
            or "V2" not in have.get("HyperVGenerations", "V2")):
        continue
    if sku.get("restrictions") and any(r.get("type") == "Location" for r in sku["restrictions"]):
        blocked += 1
        continue
    if cores > total or cores > usage.get(sku["family"].lower(), 0):
        blocked += 1
        continue
    amd = re.search(r"\da", sku["name"]) is not None
    sizes.append((-cores, -memory, not amd, "d" in sku["name"].split("_")[1], -int(sku["name"][-1]), sku["name"]))
print(f"# {total} Kerne frei, {len(sizes)} passende Größen, {blocked} gesperrt")
for cores, memory, *_, name in sorted(sizes)[:6]:
    print(name, -cores, int(-memory))
EOF
}

create_server() {
    local region size cores memory
    for region in "${REGIONS[@]}"; do
        if ! usable_sizes "$region" > "$WORK/sizes"; then
            echo "     $region: keine Auskunft"
            continue
        fi
        echo "     $region: $(sed -n '1s/^# //p' "$WORK/sizes")"
        while read -r size cores memory <&3; do
            echo "       Versuch: $size mit $cores Kernen und $memory GB"
            # The user name and the key are required, but the server accepts no connections.
            if azure vm create --resource-group "$GROUP" --name "basalt-$region" --location "$region" \
                --size "$size" --image Canonical:ubuntu-24_04-lts:server:latest \
                --os-disk-size-gb 512 --storage-sku Premium_LRS --os-disk-caching ReadWrite \
                --os-disk-delete-option Delete --nic-delete-option Delete \
                --admin-username basaltadmin --generate-ssh-keys --nsg-rule NONE \
                --public-ip-sku Standard --custom-data "$WORK/user-data" \
                < /dev/null > /dev/null 2> "$WORK/error"; then
                return 0
            fi
            if ! grep -qiE "quota|SkuNotAvailable|NotAvailableForSubscription|AllocationFailed|OverconstrainedAllocation|DisallowedBy|LocationNotAvailable|not available|not supported" "$WORK/error"; then
                cat "$WORK/error"
                fail "Der Server wurde nicht angelegt."
            fi
            echo "       abgelehnt: $(tr '\n' ' ' < "$WORK/error" | cut -c1-300)"
        done 3< <(grep -v '^#' "$WORK/sizes")
    done
    fail "Das Konto erlaubt keinen passenden Server."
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
check_account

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
        echo "3/3  Passenden Server suchen und anlegen (bis zu 15 Minuten)"
        create_server
        echo
        echo "FERTIG. Der Server baut jetzt allein weiter, das Fenster kann zu."
        echo "In etwa 10 Minuten gibt es den ersten Stand. Diese Adressen bitte aufheben:"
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
        state=$(azure vm show --show-details --resource-group "$GROUP" --name "$server" \
            --query powerState --output tsv)
        if [[ $state == "VM running" ]]; then
            azure vm restart --resource-group "$GROUP" --name "$server"
        else
            azure vm start --resource-group "$GROUP" --name "$server"
        fi
        echo "FERTIG. Der Server startet neu, holt den neuesten Quellcode und baut weiter."
    fi
    ;;
delete)
    read -rp "Server und alle Dateien darauf endgültig löschen? Zum Bestätigen LOESCHEN eingeben: " answer
    [[ $answer == LOESCHEN ]] || { echo "Nichts gelöscht."; exit 0; }
    echo "Wird gelöscht, das dauert ein paar Minuten"
    azure group delete --name "$GROUP" --yes
    echo "FERTIG. Alles gelöscht."
    ;;
esac
