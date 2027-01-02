#!/usr/bin/env bash
# Baut APK, Windows- und Webversion vom aktuellen Stand (Version vorher mit tools/version.sh setzen).
#   GODOT=/pfad/godot KEYSTORE=/pfad/holzlaster.keystore ANDROID_HOME=/pfad/sdk JAVA_HOME=/pfad/jdk \
#   tools/build.sh zielordner
# VORLAGEN: Ordner mit Godots Exportvorlagen (sonst der übliche Ort im Benutzerordner).
# Immer denselben Keystore benutzen, sonst lehnt Android das Update ab.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GODOT:?}" "${KEYSTORE:?}" "${ANDROID_HOME:?}" "${JAVA_HOME:?}"
mkdir -p "${1:?Zielordner fehlt}"; OUT=$(cd "$1" && pwd)
VERSION=$(grep -oP 'VERSION := "\K[^"]+' scripts/build_info.gd); BUILD=$(grep -oP 'BUILD := \K\d+' scripts/build_info.gd)
if ! grep -q "version/code=$BUILD\$" export_presets.cfg || ! grep -q "version/name=\"$VERSION\"" export_presets.cfg; then
	echo "Versionsangaben passen nicht zusammen, tools/version.sh benutzen"; exit 1
fi
GV=4.7.1.stable
VORLAGEN=${VORLAGEN:-$HOME/.local/share/godot/export_templates/$GV}
TEMPLATE="$VORLAGEN/android_release.apk" tools/bt_build.sh

# Eigene Godot-Einstellungen, die des Benutzers bleiben unberührt
T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT
export XDG_CONFIG_HOME=$T/config XDG_DATA_HOME=$T/data XDG_CACHE_HOME=$T/cache
mkdir -p "$T/config/godot" "$T/data/godot/export_templates" "$T/cache" "$T/aus"
ln -s "$VORLAGEN" "$T/data/godot/export_templates/$GV"
cat > "$T/config/godot/editor_settings-4.7.tres" <<S
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/java_sdk_path = "$JAVA_HOME"
export/android/android_sdk_path = "$ANDROID_HOME"
S
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=$KEYSTORE
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=${KEY_ALIAS:-androiddebugkey}
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=${KEY_PASS:-android}
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --export-release Android "$T/aus/Holzlaster-Rallye.apk"
"$GODOT" --headless --path . --export-release Windows "$T/aus/Holzlaster-Rallye.exe"
(cd "$T/aus" && python3 -m zipfile -c Holzlaster-Rallye-Windows.zip Holzlaster-Rallye.exe)
GODOT=$GODOT VORLAGEN=$VORLAGEN tools/web.sh "$T/aus"

# Signatur und Bluetooth-Teil der fertigen APK prüfen
SIGNER=$(ls -d "$ANDROID_HOME"/build-tools/*/apksigner | sort -V | tail -1)
CERT=$("$SIGNER" verify --print-certs "$T/aus/Holzlaster-Rallye.apk" | grep -oP 'certificate SHA-256 digest: \K\w+' | sort -u)
[ -n "$CERT" ] || { echo "APK ist nicht gültig signiert"; exit 1; }
if [ -n "${CERT_SHA256:-}" ] && [ "$CERT" != "$CERT_SHA256" ]; then
	echo "Falscher Signierschlüssel: Das Update ließe sich nicht über die App installieren"; exit 1
fi
python3 - "$T/aus/Holzlaster-Rallye.apk" <<'P'
import sys, zipfile
assert "classes2.dex" in zipfile.ZipFile(sys.argv[1]).namelist(), "Bluetooth-Klasse fehlt in der APK"
P
cp "$T/aus/Holzlaster-Rallye.apk" "$T/aus/Holzlaster-Rallye-Windows.zip" "$T/aus/Holzlaster-Rallye-Web.zip" "$OUT/"
echo "Fertig: Version $VERSION, Build $BUILD, Zertifikat $CERT"
