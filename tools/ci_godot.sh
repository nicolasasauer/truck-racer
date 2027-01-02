#!/usr/bin/env bash
# Legt Godot (und mit --vorlagen die Exportvorlagen) auf dem CI-Runner ab, geprüft per Prüfsumme.
# Bleibt in ~/.cache/holzlaster-ci liegen, geladen wird nur beim ersten Mal. Setzt GODOT und VORLAGEN.
set -euo pipefail
V=4.7.1-stable; DIR="$HOME/.cache/holzlaster-ci/$V"; URL="https://github.com/godotengine/godot/releases/download/$V"
TMP=$(mktemp -d); trap 'rm -rf "${TMP:?}"' EXIT
mkdir -p "$DIR/vorlagen"
lade() { curl -fsSL --retry 5 --retry-all-errors -o "$2" "$URL/$1"; }
SUMME="32f8d7596c4b41185512b1c49d69f2da3be018fd784a53e349fa92a98a97bcde  $DIR/godot"
if ! sha256sum -c --status <<<"$SUMME" 2>/dev/null; then
	lade "Godot_v${V}_linux.x86_64.zip" "$TMP/g.zip"; python3 -m zipfile -e "$TMP/g.zip" "$TMP/g"
	mv "$TMP/g/Godot_v${V}_linux.x86_64" "$DIR/godot"; chmod +x "$DIR/godot"; sha256sum -c <<<"$SUMME"
fi
echo "GODOT=$DIR/godot" >> "${GITHUB_ENV:-/dev/stdout}"
[ "${1:-}" = --vorlagen ] || exit 0
SUMMEN="0e876f4825096d6004e79b9003736f85a7ed0bd1a8bb8336db4fdce872247b51  $DIR/vorlagen/android_release.apk
76269a403bb832599edeee4432a5b7a7e88c018eb5c9c798dfd8289359b0ec07  $DIR/vorlagen/windows_release_x86_64.exe
8f04c65f97c4c91c3ec09a47e1472249a8650ca1e10dcc5a70a9ed1bc980c043  $DIR/vorlagen/windows_release_x86_64_console.exe
b7b7d7da29fc6cc2f4934fdd26cc571a40e7af57f716ea3eb7e18da720dae28a  $DIR/vorlagen/web_nothreads_release.zip
233b4ce93ffa3c6bc967b45dcfcdf2d29c7d65878d0af6d2fc7c95661d585013  $DIR/vorlagen/version.txt"
if ! sha256sum -c --status <<<"$SUMMEN" 2>/dev/null; then
	echo "Lade Exportvorlagen (einmalig, gut 1 GB)"
	lade "Godot_v${V}_export_templates.tpz" "$TMP/v.zip"
	python3 - "$TMP/v.zip" "$DIR/vorlagen" <<'P'
import shutil, sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
for n in ("android_release.apk", "windows_release_x86_64.exe", "windows_release_x86_64_console.exe", "web_nothreads_release.zip", "version.txt"):
    with z.open("templates/" + n) as a, open(sys.argv[2] + "/" + n, "wb") as b: shutil.copyfileobj(a, b)
P
	sha256sum -c <<<"$SUMMEN"
fi
echo "VORLAGEN=$DIR/vorlagen" >> "${GITHUB_ENV:-/dev/stdout}"
