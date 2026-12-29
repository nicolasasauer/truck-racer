#!/usr/bin/env bash
# Webseite fertig zum Hochladen:  tools/webseite.sh zielordner [ordner mit APK und Windows-ZIP]
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:?Zielordner fehlt}; mkdir -p "$OUT"
cp website/* "$OUT/"
V=$(grep -oP 'VERSION := "\K[^"]+' scripts/build_info.gd)
sed -i "s#<b data-version>[^<]*</b>#<b data-version>$V</b>#g" "$OUT/index.html"
if [ -n "${2:-}" ]; then cp "$2/Holzlaster-Rallye.apk" "$2/Holzlaster-Rallye-Windows.zip" "$OUT/"; fi
echo "Webseite für Version $V in $OUT"
