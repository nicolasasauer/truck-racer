# Holzlaster Rallye (MVP 0.2)

LKW-Rennen auf Zeit: 4 LKWs, 3 Strecken, Godot 4.7.1, GDScript, Android.

## Starten
- Godot 4.7.1 öffnen, Ordner importieren, F5.
- PC-Steuerung: Pfeiltasten oder WASD.
- APK bauen: Projekt > Exportieren > Android (Export-Vorlagen und Android-SDK nötig).

## Aufbau
| Datei | Inhalt |
|---|---|
| `scripts/catalog.gd` | LKWs, Farben und Strecken mit allen Werten |
| `scripts/truck_sim.gd` | Fahrphysik, alle Stellschrauben oben als Konstanten |
| `scripts/track.gd` | Gelände, Straße und Deko aus dem Streckeneintrag |
| `scripts/truck.gd` | LKW-Modell, Klang, Anzeige des Mitspielers |
| `scripts/net.gd` | Verbindung über WLAN/Hotspot |
| `scripts/hud.gd` | Menüs und Touch-Steuerung |
| `scripts/game.gd` | Spielablauf, Kamera, Autopilot |

## Tests
- `godot --headless -s tests/fahrverhalten.gd`
- `godot --fixed-fps 60 --resolution 1280x720 -s tests/ablauf.gd`
- `godot --headless -s tests/messung.gd` (Fahrwerte und Streckenprüfung)
- `godot --headless -s tests/netz.gd -- --rolle=host` und parallel `--rolle=gast` (optional `--schlecht`)

## Bluetooth nachrüsten
Das Spiel spricht nur mit Godots `MultiplayerPeer`. Ein Bluetooth-Peer wird in
`net.gd` an `_use_peer()` übergeben, der Rest bleibt gleich.
Pro Zustand werden 7 Zahlen (28 Byte) übertragen, 20-mal pro Sekunde.

Schrift: Barlow Condensed (OFL, siehe `fonts/OFL.txt`).
