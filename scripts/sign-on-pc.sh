#!/bin/bash
# Fertigen Build auf dem eigenen PC signieren, etwa in Ubuntu unter Windows (WSL 2).
#
# Der Quellbaum ist dafür nicht nötig. Das Skript lädt den Build aus dem Speicher, prüft ihn, legt
# beim ersten Mal die Schlüssel an, signiert und legt das Ergebnis in einen Ordner unter Windows.
# Es schreibt nichts auf das Tablet. Nach einem Abbruch einfach noch einmal starten.
#
# Die Schlüssel bleiben auf diesem PC. Wer sie hat, kann Updates für das Tablet signieren. Ohne sie
# gibt es keine Updates mehr, ohne das Tablet zu löschen.
#
# Aufruf: sign-on-pc.sh <Ordner im Speicher, z. B. 2026123000> [Zielordner]

set -o errexit -o nounset -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

readonly TREE=${BASALT_SIGN_DIR:-$HOME/basalt-signieren}
readonly NEEDED_GB=${BASALT_NEEDED_GB:-35} PACKAGES=(git curl unzip zip openssl python3 openjdk-21-jre-headless)

say() { printf '\n== %s\n' "$*"; }

[[ $# -ge 1 && $1 =~ ^20[0-9]{8}(-[0-9]+)?$ ]] || die "Aufruf: sign-on-pc.sh <Ordner im Speicher> [Zielordner]"
readonly PLACE=$1 BUILD=${1%%-*}
if [[ $# -ge 2 ]]; then
    target=$2
else
    profile=$(cd /mnt/c 2> /dev/null && cmd.exe /c 'echo %USERPROFILE%' 2> /dev/null | tr -d '\r') || profile=
    [[ -n $profile ]] || die "Windows-Ordner nicht gefunden, bitte einen Zielordner angeben"
    target=$(wslpath "$profile")/BasaltOS
fi
umask 077
mkdir -p "$target" "$TREE/.repo" "$TREE/releases"
target=$(realpath "$target")
# release.sh has its own lock, but the download and the copy need one too.
exec 8> "$TREE/.repo/basalt-sign.lock"
flock --nonblock 8 || die "Das Signieren läuft schon in $TREE"

# The virtual disk of WSL always looks empty enough, the space comes from drive C:.
disk=$TREE
[[ ! -d /mnt/c/Windows ]] || disk=/mnt/c
free=$(($(df --output=avail -k "$disk" | tail -1) / 1024 / 1024))
[[ $free -ge $NEEDED_GB || -e $TREE/releases/$BUILD/.complete ]] ||
    die "Nur $free GB frei, für das Signieren braucht es $NEEDED_GB GB"

say "Programme"
missing=()
for package in "${PACKAGES[@]}"; do
    [[ $(dpkg-query -W -f '${Status}' "$package" 2> /dev/null) == *"ok installed" ]] || missing+=("$package")
done
if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Es fehlen: ${missing[*]}. Ubuntu fragt gleich nach deinem Ubuntu-Passwort."
    sudo apt-get update -q
    sudo apt-get install -qy --no-install-recommends "${missing[@]}"
fi

say "Build $PLACE herunterladen"
address=$TREE/adresse
if [[ ! -s $address ]]; then
    read -rp "Adresse des Speichers einfügen: " url
    # https://<account>.blob.core.windows.net/<container>?<signature>
    [[ $url =~ ^https://[a-z0-9]+\.blob\.core\.windows\.net/[a-z0-9-]+/?\?[^\ ]+$ ]] || die "Das ist keine passende Adresse"
    echo "$url" > "$address"
fi
url=$(< "$address")
# Continues an interrupted download. Returns 44 when the storage doesn't have the file. The address stays
# out of the list of processes. Errexit doesn't work in a function that is called in a condition.
download() { # <name>
    local name=$1 status
    status=$(curl --fail --silent --show-error --retry 5 --continue-at - --output "$name.partial" \
        --write-out '%{http_code}' --config - <<< "url = \"${url%%\?*}/$PLACE/$name?${url#*\?}\"") || {
        [[ $status != 404 ]] || return 44
        return 1
    }
    mv "$name.partial" "$name"
}
# A list that was cut off would hide missing files.
check_list() {
    local name
    ! grep -qvE '^[0-9a-f]{64} [ *][a-zA-Z0-9_][a-zA-Z0-9_.-]*$' SHA256SUMS || return 1
    for name in build-info.txt manifest.xml "$DEVICE-otatools.zip" "$DEVICE-target_files.zip"; do
        [[ $(cut -c67- SHA256SUMS | grep -cxF "$name") -eq 1 ]] || return 1
    done
}
release=$TREE/releases/$BUILD
mkdir -p "$release"
cd "$release"
if [[ -e .place && $(< .place) != "$PLACE" ]]; then
    die "$release gehört zu $(< .place). Diesen Ordner bitte zuerst löschen"
fi
echo "$PLACE" > .place
if [[ -e .complete ]] && ! { check_list && sha256sum --check --quiet SHA256SUMS; }; then
    echo "Dateien auf diesem PC haben sich verändert und werden neu geladen."
    rm .complete
fi
if [[ ! -e .complete ]]; then
    rm -f SHA256SUMS.partial
    # SHA256SUMS is uploaded last, so without it the build isn't complete.
    download SHA256SUMS || die "$PLACE ist nicht (vollständig) im Speicher"
    check_list || die "SHA256SUMS ist unvollständig, bitte noch einmal starten"
    while read -r sum name; do
        name=${name#\*}
        [[ ! -e $name ]] || ! sha256sum --check --status <<< "$sum  $name" || continue
        echo "$name"
        rm -f "$name"
        code=0
        download "$name" 2> error || code=$?
        [[ $code -ne 0 ]] || continue
        [[ $code -eq 44 ]] || { cat error >&2; die "$name konnte nicht geladen werden, bitte noch einmal starten"; }
        # Files over 4000 MiB are stored in parts.
        for ((i = 0; i < 100; i++)); do
            part=$(printf '%s.part-%02d' "$name" "$i")
            code=0
            [[ -e $part ]] || download "$part" 2> error || code=$?
            if [[ $code -ne 0 ]]; then
                [[ $i -eq 0 || $code -ne 44 ]] || break
                cat error >&2
                die "$name konnte nicht geladen werden, bitte noch einmal starten"
            fi
            echo "  Teil $((i + 1))"
        done
        cat "$name".part-* > "$name.joined"
        mv "$name.joined" "$name"
        rm "$name".part-*
    done < SHA256SUMS
    sha256sum --check --quiet SHA256SUMS || die "Die Dateien sind beschädigt, $release löschen und neu starten"
    touch .complete
fi
echo "Vollständig, Prüfsummen stimmen."

say "Hilfsdateien von GrapheneOS"
source_file() { # <path of the project> <file>: the version that belongs to the build
    local commit project url
    commit=$(grep -oE "<project [^>]*path=\"$1\"[^>]*>" manifest.xml | grep -oE ' revision="[0-9a-f]{40}"' | cut -d'"' -f2)
    project=$(grep -oE "<project [^>]*path=\"$1\"[^>]*>" manifest.xml | grep -oE ' name="[^"]+"' | cut -d'"' -f2)
    [[ -n $commit && -n $project ]] || die "$1 fehlt in manifest.xml"
    local dir=$TREE/.repo/$project-$commit
    if [[ ! -e $dir/$2 ]]; then
        rm -rf "$dir"
        git init -q "$dir"
        git -C "$dir" remote add origin "https://github.com/GrapheneOS/$project"
        # Git checks that the content belongs to the commit.
        git -C "$dir" fetch -q --depth 1 --filter=blob:none origin "$commit"
        git -C "$dir" checkout -q "$commit" -- "$2"
    fi
    install -D "$dir/$2" "$TREE/$1/$2"
}
source_file development tools/make_key
source_file external/avb avbtool.py
rm -rf "$TREE/script"
unzip -qo nabu-otatools.zip 'script/*' -d "$TREE"

cd "$TREE"
if [[ ! -e keys/$DEVICE/avb.pem ]]; then
    say "Eigene Schlüssel anlegen"
    echo "Denk dir eine lange Passphrase aus und schreib sie auf Papier. Beim Tippen erscheint nichts."
    echo "Ohne die Passphrase und die Schlüssel gibt es später keine Updates, ohne das Tablet zu löschen."
    "$BASALT_DIR/scripts/generate-keys.sh" "$TREE"
fi
# The keys are encrypted with the passphrase.
backup=$target/schluessel-sicherung-$(sha256sum "keys/$DEVICE/avb_pkmd.bin" | cut -c1-8).zip
if [[ ! -e $backup ]]; then
    (cd keys && zip -qr "$TREE/backup.zip" "$DEVICE")
    mv "$TREE/backup.zip" "$backup"
fi

say "Prüfen und signieren, das dauert etwa eine halbe Stunde"
"$BASALT_DIR/scripts/release.sh" "$BUILD" "$TREE"

say "Nach Windows kopieren"
variant=$(sed -n 's/^VARIANT=//p' "$release/build-info.txt")
result=$target/$PLACE-$variant
# The earlier result stays until the new one is complete. It is in .old while the new one takes its place.
restore() { [[ -e $result || ! -e $result.old ]] || mv "$result.old" "$result"; }
restore
trap restore EXIT
rm -rf "$result.partial"
cp -R "$release/publish" "$result.partial"
(cd "$result.partial" && sha256sum --check --quiet SHA256SUMS)
rm -rf "$result.old"
[[ ! -e $result ]] || mv "$result" "$result.old"
mv "$result.partial" "$result"
rm -rf "$result.old"
# Only the downloaded build stays. It is needed to sign again.
rm -rf "${release:?}/publish" "${release:?}/release-$DEVICE-$BUILD"

cat <<END

Fertig: $result
Sicherung der Schlüssel: $backup
Kopiere die Sicherung auf einen USB-Stick und bewahre die Passphrase getrennt davon auf.
Am Tablet wurde nichts geändert.
END
