#!/bin/bash
# Build on a Google Cloud server. Runs in the Cloud Shell, next to basalt.bundle and
# server-setup.sh.
#
# Usage: bash google-start.sh            create the server and start the build
#        bash google-start.sh status     show the progress
#        bash google-start.sh logs       download the log
#        bash google-start.sh delete     delete the server and everything on it

set -o errexit -o nounset -o pipefail
readonly NAME=basalt
readonly ZONE=europe-west4-a
cd "$(dirname "${BASH_SOURCE[0]}")"

remote() { gcloud compute ssh "$NAME" --zone="$ZONE" --quiet --command="$1"; }

case ${1:-start} in
start)
    for file in basalt.bundle server-setup.sh; do
        [[ -s $file ]] || { echo "FEHLER: $file fehlt. Bitte zuerst hochladen."; exit 1; }
    done
    echo "1/3  Compute Engine einschalten (dauert beim ersten Mal ein paar Minuten)"
    gcloud services enable compute.googleapis.com
    echo "2/3  Server anlegen"
    if gcloud compute instances describe "$NAME" --zone="$ZONE" > /dev/null 2>&1; then
        echo "     ist schon vorhanden"
    else
        # The server gets no access to the Google account.
        gcloud compute instances create "$NAME" --zone="$ZONE" \
            --machine-type=e2-highmem-8 \
            --image-family=ubuntu-2404-lts-amd64 --image-project=ubuntu-os-cloud \
            --boot-disk-size=500GB --boot-disk-type=pd-balanced \
            --no-service-account --no-scopes \
            --metadata-from-file=startup-script=server-setup.sh || {
            echo
            echo "FEHLER: Der Server wurde nicht angelegt. Bitte den Text oben schicken."
            exit 1
        }
    fi
    echo "3/3  Quellcode hochladen"
    for try in {1..12}; do
        if gcloud compute scp basalt.bundle "$NAME:" --zone="$ZONE" --quiet; then
            echo
            echo "FERTIG. Der Server baut jetzt allein weiter, das Fenster kann zu."
            echo "Stand ansehen:  bash google-start.sh status"
            exit 0
        fi
        echo "     Server startet noch, neuer Versuch in ${RETRY_DELAY:-15} Sekunden ($try von 12)"
        sleep "${RETRY_DELAY:-15}"
    done
    echo "FEHLER: Hochladen nicht möglich. Bitte den Text oben schicken."
    exit 1
    ;;
status)
    remote basalt-status
    ;;
logs)
    gcloud compute scp "$NAME:basalt-logs.tar.gz" . --zone="$ZONE" --quiet
    cloudshell download basalt-logs.tar.gz
    ;;
delete)
    read -rp "Server und alle Dateien darauf endgültig löschen? Zum Bestätigen LOESCHEN eingeben: " answer
    [[ $answer == LOESCHEN ]] || { echo "Nichts gelöscht."; exit 1; }
    gcloud compute instances delete "$NAME" --zone="$ZONE" --quiet
    ;;
*)
    echo "Unbekannt: $1 (möglich: status, logs, delete)"
    exit 1
    ;;
esac
