#!/usr/bin/env bash
# Übersetzt die Bluetooth-Klasse und baut sie in Godots Android-Vorlage ein.
# Braucht nur ein JDK (17+) und Python, kein Android-SDK. Lädt einmalig zwei Bibliotheken:
#   android-all (Robolectric, Apache 2.0) als Android-Schnittstelle, r8/d8 (Google) als Übersetzer.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT_VERSION=4.7.1.stable
TEMPLATE=${TEMPLATE:-$HOME/.local/share/godot/export_templates/$GODOT_VERSION/android_release.apk}
LIB=${LIB:-build/lib}; TMP=build/bt
mkdir -p "$LIB" "$TMP/cls" "$TMP/test"; touch build/.gdignore
ALL=16-robolectric-13921718-2; R8=8.13.19
get() { [ -s "$2" ] || { curl -fL --retry 8 --retry-delay 5 --retry-all-errors -o "$2.part" "$1" && mv "$2.part" "$2"; }; }
get "https://repo.maven.apache.org/maven2/org/robolectric/android-all/$ALL/android-all-$ALL.jar" "$LIB/android-all.jar"
get "https://dl.google.com/dl/android/maven2/com/android/tools/r8/$R8/r8-$R8.jar" "$LIB/r8.jar"
javac -encoding UTF-8 -nowarn -source 11 -target 11 -cp "$LIB/android-all.jar" -d "$TMP/cls" android_bt/src/eu/nicolasiot/holzlaster/*.java
javac -encoding UTF-8 -cp "$TMP/cls" -d "$TMP/test" android_bt/test/FramesTest.java
java -Dfile.encoding=UTF-8 -cp "$TMP/cls:$TMP/test" eu.nicolasiot.holzlaster.FramesTest
JH=${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")}
java -cp "$LIB/r8.jar" com.android.tools.r8.D8 --release --min-api 24 --lib "$JH" --lib "$LIB/android-all.jar" \
  --output "$TMP" "$TMP"/cls/eu/nicolasiot/holzlaster/*.class
python3 tools/bt_template.py "$TEMPLATE" "$TMP/classes.dex" build/holz_template.apk
