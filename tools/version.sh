#!/usr/bin/env bash
# Neue Version eintragen und den Build hochzählen:  tools/version.sh 0.9.0 [--netz]
#   --netz  zusätzlich die Netzversion erhöhen (alte und neue Version können nicht zusammen fahren)
# Kommt die Änderung per PR auf main, baut die CI daraus automatisch ein Release.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=${1:?Version fehlt, z. B. 0.9.0}
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version bitte als 1.2.3"; exit 1; }
I=scripts/build_info.gd
BUILD=$(( $(grep -oP 'BUILD := \K\d+' $I) + 1 ))
sed -i "s/VERSION := .*/VERSION := \"$VERSION\"/; s/BUILD := .*/BUILD := $BUILD/; s/DATE := .*/DATE := \"$(TZ=Europe/Berlin date +%d.%m.%Y)\"/" $I
if [ "${2:-}" = --netz ]; then sed -i "s/NET := .*/NET := $(( $(grep -oP 'NET := \K\d+' $I) + 1 ))/" $I; fi
sed -i "s#version/code=.*#version/code=$BUILD#; s#version/name=.*#version/name=\"$VERSION\"#" export_presets.cfg
sed -i "s#config/version=.*#config/version=\"$VERSION\"#" project.godot
echo "Version $VERSION, Build $BUILD"
