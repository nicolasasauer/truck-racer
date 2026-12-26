#!/usr/bin/env bash
# GODOT=/pfad/godot tests/sitzung.sh
cd "$(dirname "$0")/.."; H=$(mktemp); J=$(mktemp)
"$GODOT" --headless --path . --audio-driver Dummy -s tests/sitzung.gd -- --rolle=host >"$H" 2>&1 & HP=$!
sleep 1.5
"$GODOT" --headless --path . --audio-driver Dummy -s tests/sitzung.gd -- --rolle=gast >"$J" 2>&1 & GP=$!
( for i in $(seq 1 400); do grep -q "PAUSE JETZT" "$J" && { kill -STOP $GP; sleep 14; kill -CONT $GP; break; }; sleep 0.3; done ) &
wait $HP; echo "host exit $?"; wait $GP; echo "gast exit $?"
grep -hE "^\[|SCRIPT|at: .*gd|crash" "$H"; echo; grep -hE "^\[|SCRIPT|at: .*gd|crash" "$J"
