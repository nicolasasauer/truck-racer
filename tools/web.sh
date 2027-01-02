#!/usr/bin/env bash
# Baut die Webversion als Holzlaster-Rallye-Web.zip (braucht weder Android-SDK noch Schlüssel).
#   GODOT=/pfad/godot VORLAGEN=/pfad/exportvorlagen tools/web.sh zielordner
# Die Seite drumherum (/spielen) liegt im Repo der Webseite, dort holt spiel-holen.sh das Archiv ab.
# Die Engine wird gepackt ausgeliefert: entpackt ist sie größer als die 25 MiB je Datei, die
# Cloudflare erlaubt. Das Auspacken übernimmt die Seite im Browser.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GODOT:?}"
mkdir -p "${1:?Zielordner fehlt}"; OUT=$(cd "$1" && pwd)
GV=4.7.1.stable
VORLAGEN=${VORLAGEN:-$HOME/.local/share/godot/export_templates/$GV}
T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT
export XDG_CONFIG_HOME=$T/config XDG_DATA_HOME=$T/data XDG_CACHE_HOME=$T/cache
mkdir -p "$T/config" "$T/data/godot/export_templates" "$T/cache" "$T/web"
ln -s "$VORLAGEN" "$T/data/godot/export_templates/$GV"
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --export-release Web "$T/web/spiel.html"
cd "$T/web"
[ -s spiel.wasm ] && [ -s spiel.pck ] || { echo "Webversion ist unvollständig"; exit 1; }
gzip -9 -n spiel.wasm   # -n: ohne Zeitstempel, damit sich die Datei nur mit Godot ändert
rm -f "$OUT/Holzlaster-Rallye-Web.zip"
python3 -m zipfile -c "$OUT/Holzlaster-Rallye-Web.zip" spiel.js spiel.pck spiel.wasm.gz spiel.audio.worklet.js spiel.audio.position.worklet.js
