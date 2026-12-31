#!/bin/bash
# Checks of this repository that don't need the Android source tree.
#
# Usage: check_source.sh

set -o errexit -o nounset -o pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

failed=0
fail() {
    echo "FAILED   $*"
    failed=1
}

# Everything that has to stay out of the repository: signing keys and binaries.
if grep_output=$(git grep -lIE -e '-----BEGIN ([A-Z]+ )*PRIVATE KEY-----'); then
    fail "private keys: $grep_output"
fi
while IFS= read -r file; do
    case $file in
        # The logo, and the animation from tools/make_bootanimation.py
        device/basalt/nabu/media/logo.png | device/basalt/nabu/media/bootanimation.zip) ;;
        # Wallpaper from tools/look/wallpaper.py, icons from tools/look/render.py, and the font.
        # docs/herkunft-und-lizenzen.md says where it comes from.
        device/basalt/look/home/res/drawable*-nodpi/wallpaper.jpg) ;;
        device/basalt/look/icons/*/res/mipmap-xxxhdpi/*ground.png | \
            device/basalt/look/icons/*/res/mipmap-xxxhdpi/monochrome.png) ;;
        device/basalt/look/fonts/HankenGrotesk.ttf | device/basalt/look/fonts/HankenGrotesk-Italic.ttf) ;;
        keys/* | */keys/* | *.pk8 | *.pem | *.key | *.jks | *.p12) fail "key file: $file" ;;
        *) [[ ! -s $file ]] || grep -qI '' "$file" || fail "unknown binary: $file" ;;
    esac
done < <(git ls-files)

mapfile -t shell_scripts < <(git ls-files '*.sh' ':!device')
shellcheck --version | grep '^version:'
shellcheck --severity=warning --external-sources --source-path=SCRIPTDIR "${shell_scripts[@]}" ||
    fail "shellcheck"
while IFS= read -r file; do
    [[ -x $file ]] || fail "not executable: $file"
done < <(git ls-files 'scripts/*.sh' 'tests/*.sh' 'tools/*.sh' tests/verify_release.py)

while IFS= read -r file; do
    python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$file" ||
        fail "Python syntax: $file"
done < <(git ls-files '*.py')

while IFS= read -r file; do
    xmllint --noout "$file" || fail "XML: $file"
done < <(git ls-files '*.xml')
python3 - manifests/basalt.xml <<'EOF' || fail "every project in the manifest needs a commit as revision"
import re, sys
import xml.etree.ElementTree as ET
projects = ET.parse(sys.argv[1]).findall("project")
loose = [p.get("path") for p in projects if not re.fullmatch("[0-9a-f]{40}", p.get("revision", ""))]
print(f"{len(projects)} projects in the manifest", *loose)
sys.exit(bool(loose or not projects))
EOF

patches=0
while IFS= read -r file; do
    git apply --numstat "$file" > /dev/null || fail "damaged patch: $file"
    patches=$((patches + 1))
done < <(git ls-files 'patches/*.patch')
echo "$patches patches readable (not applied, that needs the source tree)"

[[ $failed -eq 0 ]] && echo "ok"
exit $failed
