#!/usr/bin/env bash
# Alle automatischen Prüfungen ohne Bildschirm, lokal und in der CI gleich.
# GODOT=/pfad/godot tests/ci.sh      (Protokolle landen in build/ci)
cd "$(dirname "$0")/.." || exit 1
: "${GODOT:?GODOT=/pfad/zu/godot setzen}"; export GODOT
OUT=build/ci; mkdir -p "$OUT"; touch build/.gdignore
# Eigener Datenordner, damit keine echten Spielstände angefasst werden
XDG_DATA_HOME=$(mktemp -d); export XDG_DATA_HOME; trap 'rm -rf "$XDG_DATA_HOME"' EXIT
bad=0

# melde <Name> <Protokoll> <Exitcode>: Skriptfehler zählen auch bei Exitcode 0
melde() {
	if [ "$3" -eq 0 ] && ! grep -qE "SCRIPT ERROR|Parse Error|handle_crash|^FEHLER|\] FEHLER" "$2"; then
		echo "OK      $1"
	else
		echo "FEHLER  $1 (Exitcode $3)"; bad=$((bad + 1))
		grep -E -A3 "SCRIPT ERROR|Parse Error|handle_crash|FEHLER" "$2" | head -40
	fi
}
lauf() {  # lauf <Name> <Skript>
	timeout 300 "$GODOT" --headless --fixed-fps 60 --audio-driver Dummy --path . -s "$2" >"$OUT/$1.txt" 2>&1
	melde "$1" "$OUT/$1.txt" $?
}
sitzung() {  # sitzung <Name> [Optionen für tests/sitzung.sh]
	timeout 400 tests/sitzung.sh "${@:2}" >"$OUT/$1.txt" 2>&1
	sitzung_pruefen "$1" $?
}
sitzung_pruefen() {
	local rc=${2:-0}
	[ "$(grep -cE '^(host|gast) exit 0$' "$OUT/$1.txt")" -eq 2 ] || rc=1
	melde "$1" "$OUT/$1.txt" $rc
}

timeout 300 "$GODOT" --headless --path . --import >"$OUT/import.txt" 2>&1; melde import "$OUT/import.txt" $?
[ "$bad" -eq 0 ] || { echo "Projekt lädt nicht, weitere Prüfungen entfallen"; exit 1; }
lauf ablauf tests/ablauf.gd
lauf drift tests/drift.gd
lauf ladung tests/ladung.gd
lauf loswerden tests/loswerden.gd
lauf schaltung tests/schaltung.gd
lauf duell tests/duell.gd
lauf kollision tests/kollision.gd
grep -q " 0 am Ende verkeilt, 0 ungültig" "$OUT/kollision.txt" || { echo "FEHLER  kollision: LKWs verkeilt oder ungültig"; bad=$((bad + 1)); }
sitzung sitzung-wlan
if grep -q -- --funk tests/sitzung.gd; then sitzung sitzung-funk --funk; fi
if command -v cargo >/dev/null; then
	export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/holzlaster-ci/server}
	(cd server && cargo test -q && cargo build -q --release) >"$OUT/server.txt" 2>&1; rc=$?
	melde server "$OUT/server.txt" $rc
	if [ $rc -eq 0 ]; then
		"$CARGO_TARGET_DIR/release/holzlaster-server" 127.0.0.1:47119 127.0.0.1:47118 >"$OUT/server-lauf.txt" 2>&1 & SRV=$!
		sleep 0.5; lauf vermittlung tests/vermittlung.gd; sitzung sitzung-online --online
		for b in gast host beide; do   # gleichzeitig, jede mit eigenem Spielstand
			XDG_DATA_HOME=$(mktemp -d -p "$XDG_DATA_HOME") timeout 400 tests/sitzung.sh --online "--browser=$b" >"$OUT/sitzung-browser-$b.txt" 2>&1 &
			W="${W:-} $!"
		done
		wait $W
		for b in gast host beide; do sitzung_pruefen "sitzung-browser-$b"; done
		kill "$SRV"; wait "$SRV" 2>/dev/null
	fi
else
	echo "--      server übersprungen (kein Rust auf diesem Rechner)"
fi
if [ -d android_bt/test ] && command -v javac >/dev/null; then
	T=$(mktemp -d)
	{ javac -encoding UTF-8 -d "$T" android_bt/src/eu/nicolasiot/holzlaster/Frames.java android_bt/test/FramesTest.java &&
		java -Dfile.encoding=UTF-8 -cp "$T" eu.nicolasiot.holzlaster.FramesTest; } >"$OUT/bluetooth-pakete.txt" 2>&1
	melde bluetooth-pakete "$OUT/bluetooth-pakete.txt" $?; rm -rf "$T"
fi
echo; [ "$bad" -eq 0 ] && echo "Alles in Ordnung" || echo "$bad Prüfung(en) fehlgeschlagen"
exit $((bad > 0))
