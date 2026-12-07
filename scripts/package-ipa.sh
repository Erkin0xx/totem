#!/usr/bin/env bash
# Empaquette une app non signée en .ipa : un zip qui contient Payload/Totem.app.
# SideStore signe l'app sur l'iPad, au moment de l'installation.
#
# Usage : scripts/package-ipa.sh <Totem.xcarchive | Totem.app> <sortie.ipa>
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage : $0 <Totem.xcarchive | Totem.app> <sortie.ipa>" >&2
    exit 64
fi

input="${1%/}"
output="$2"

case "$input" in
    *.xcarchive)
        shopt -s nullglob
        apps=("$input"/Products/Applications/*.app)
        shopt -u nullglob
        if [[ ${#apps[@]} -ne 1 ]]; then
            echo "Erreur : $input doit contenir exactement une app dans Products/Applications (${#apps[@]} trouvée(s))." >&2
            exit 1
        fi
        app="${apps[0]}"
        ;;
    *.app)
        app="$input"
        ;;
    *)
        echo "Erreur : attendu une archive .xcarchive ou un paquet .app, reçu $input." >&2
        exit 64
        ;;
esac

if [[ ! -f "$app/Info.plist" ]]; then
    echo "Erreur : $app/Info.plist introuvable." >&2
    exit 1
fi

executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Info.plist")"
if [[ ! -x "$app/$executable" ]]; then
    echo "Erreur : exécutable $executable absent de $app." >&2
    exit 1
fi

mkdir -p "$(dirname "$output")"
output_abs="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir "$work/Payload"
ditto "$app" "$work/Payload/$(basename "$app")"
rm -f "$output_abs"
# -y garde les liens symboliques, -X écarte les attributs étendus de macOS.
(cd "$work" && zip -qryX "$output_abs" Payload -x '*.DS_Store')

size="$(stat -f %z "$output_abs")"
echo "IPA écrit : $output_abs ($size octets)"
