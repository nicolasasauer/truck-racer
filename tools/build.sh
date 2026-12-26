#!/usr/bin/env bash
# Baut APK und Windows-Version und zählt den Build hoch.
#   GODOT=/pfad/godot KEYSTORE=/pfad/holzlaster.keystore tools/build.sh 0.4.0 zielordner
# Immer denselben Keystore benutzen, sonst lehnt Android das Update ab.
set -euo pipefail
cd "$(dirname "$0")/.."
tools/bt_build.sh
VERSION=$1; OUT=$2
BUILD=$(( $(grep -oP 'BUILD := \K\d+' scripts/build_info.gd) + 1 ))
sed -i "s/VERSION := .*/VERSION := \"$VERSION\"/; s/BUILD := .*/BUILD := $BUILD/; s/DATE := .*/DATE := \"$(TZ=Europe/Berlin date +%d.%m.%Y)\"/" scripts/build_info.gd
sed -i "s#version/code=.*#version/code=$BUILD#; s#version/name=.*#version/name=\"$VERSION\"#" export_presets.cfg
sed -i "s#config/version=.*#config/version=\"$VERSION\"#" project.godot
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=$KEYSTORE
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=${KEY_ALIAS:-androiddebugkey}
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=${KEY_PASS:-android}
"$GODOT" --headless --path . --export-release Android "$OUT/Holzlaster-Rallye.apk"
"$GODOT" --headless --path . --export-release Windows "$OUT/Holzlaster-Rallye.exe"
echo "Fertig: Version $VERSION, Build $BUILD"
