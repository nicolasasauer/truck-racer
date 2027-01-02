# Holzlaster Rallye 

LKW-Rennen auf Zeit: 4 LKWs, 3 Strecken, Godot 4.7.1, GDScript, Android, Windows und Browser.

## Starten
- Godot 4.7.1 öffnen, Ordner importieren, F5.
- PC: WASD oder Pfeile, Leertaste = Drift, Q/E = schalten (bei Handschaltung, bringt mehr Kraft als die Automatik), R = auf die Strecke, Esc = Pause, F11 = Vollbild.
- Controller (USB/Bluetooth): linker Stick oder Steuerkreuz = lenken, RT/A = Gas, LT/B = Bremse, X = Drift, LB/RB = schalten, Y = auf die Strecke, Start = Pause. Menüs per Touch oder Maus. Am Handy und Tablet verschwinden die Touch-Knöpfe, sobald Controller oder Tastatur benutzt werden, und kommen bei Berührung wieder.
- **Neues Release:** `tools/version.sh 0.9.0` ausführen (mit `--netz`, wenn sich der Mehrspieler-Teil ändert) und per PR auf `main` bringen. Nach dem Merge prüft, baut und signiert die CI und legt unter „Releases“ APK, Windows- und Webversion ab (`.github/workflows/release.yml`). Dafür muss einmalig das Secret `KEYSTORE_BASE64` hinterlegt sein.
- Von Hand bauen: `GODOT=... KEYSTORE=... ANDROID_HOME=... JAVA_HOME=... tools/build.sh zielordner`
- **Webversion:** `GODOT=... VORLAGEN=... tools/web.sh zielordner` baut `Holzlaster-Rallye-Web.zip`, ohne Android-SDK und Schlüssel. Die Seite dazu (`/spielen`) liegt im Repo der Webseite, dort übernimmt `spiel-holen.sh` das neueste Release.
- Immer denselben Keystore verwenden, sonst nimmt Android das Update nicht an. Der Keystore gehört nicht ins Git-Repo.

## Aufbau
| Datei | Inhalt |
|---|---|
| `scripts/catalog.gd` | LKWs, Farben und Strecken mit allen Werten |
| `scripts/truck_sim.gd` | Fahrphysik, alle Stellschrauben oben als Konstanten |
| `scripts/track.gd` | Gelände, Straße und Deko aus dem Streckeneintrag |
| `scripts/truck.gd` | LKW-Modell, Klang, Anzeige des Mitspielers |
| `scripts/campaign.gd` | Kampagne: Texte, 16 Etappen, Sterne (Grenzen in `ghosts/ziele.json`) |
| `scripts/cargo.gd` | herausfliegende Ladung |
| `scripts/net.gd` | Verbindung über WLAN/Hotspot, automatische Suche |
| `scripts/web_link.gd` | WebSocket zum Server, sobald ein Browser mitfährt |
| `scripts/qr.gd`, `scanner.gd` | QR-Code erzeugen und mit der Kamera lesen |
| `scripts/hud.gd` | Menüs und Touch-Steuerung |
| `scripts/game.gd` | Spielablauf, Kamera, Autopilot |

## Vibration
Stärken und Dauern stehen gesammelt in `scripts/haptik.gd`. Der Lenkregler rastet alle 25 % spürbar, lenkt aber stufenlos.

## Tests
- `tests/ladung.gd` vergleicht jeden LKW voll, halb voll und leer. `tests/balance.gd -- --ladung=0` misst Rundenzeiten mit leerem Anhänger: Der Vorteil muss unter dem Aufschlag von 10 s bleiben (`_cargo_fine` in `game.gd`).
- `GODOT=/pfad/godot tests/ci.sh` führt alle automatischen Prüfungen ohne Bildschirm aus. Dasselbe Skript läuft bei jedem PR und auf `main` über GitHub Actions (`.github/workflows/ci.yml`).
- `godot --headless -s tests/fahrverhalten.gd`
- `godot --fixed-fps 60 --resolution 1280x720 -s tests/ablauf.gd`
- `godot --headless -s tests/messung.gd` (Fahrwerte und Streckenprüfung)
- `godot --headless -s tests/netz.gd -- --rolle=host` und parallel `--rolle=gast` (optional `--schlecht`)

- `tests/drift.gd`, `tests/qr.gd`; `tests/aufnahme.gd` nach Änderungen an Fahrphysik oder Strecken neu laufen lassen

## Multiplayer
Der Gastgeber bietet WLAN/Hotspot (ENet) und Bluetooth gleichzeitig an, der Gast nimmt, was
zuerst klappt. Der QR-Code enthält eine Spielkennung und die WLAN-Adressen.

- **Bluetooth:** nur Android 12 und neuer, ohne Koppeln (BLE-Aussendung + L2CAP-Kanal).
  Java in `android_bt/`, Zugriff über `scripts/bt_link.gd`, Anbindung an Godot in `scripts/bt_peer.gd`.
- `tools/bt_build.sh` baut die Klasse in Godots Android-Vorlage ein, `tools/build.sh` ruft es selbst auf.
- Kollision zwischen Spielern: `TruckSim.collide_truck()`, jedes Gerät stößt nur den eigenen LKW.
- Pro Zustand gehen 9 Zahlen (36 Byte) übers Netz, 20-mal pro Sekunde.
- Sitzungstest zu zweit: `GODOT=... tests/sitzung.sh`, mit `--funk` über nachgebildetes Bluetooth.

Schrift: Barlow Condensed (OFL, siehe `fonts/OFL.txt`).

## Online fahren
Zwei Spieler finden sich per Raumcode über den kleinen Vermittlungsserver in [`server/`](server/README.md). Android, Windows und Browser können zusammen fahren:

- **App gegen App:** ENet über UDP.
- **Ein Browser dabei:** WebSocket (`scripts/web_link.gd`), weil Browser kein UDP dürfen. Ein Gastgeber in der App wartet auf beiden Wegen und nimmt, wer zuerst kommt.
- **Spielername:** freiwillig, höchstens 12 Zeichen, liegt nur auf dem eigenen Gerät und geht beim Verbinden direkt an den Mitfahrer (`scripts/rufname.gd`). Der Server speichert ihn nicht.
- Sitzungstest: `GODOT=... tests/sitzung.sh --online --browser=gast` (oder `host`, `beide`), vorher `holzlaster-server 127.0.0.1:47119 127.0.0.1:47118` starten.

## Lizenz
Das Spiel steht unter der [GNU GPL v3](LICENSE): Benutzen, ändern und weitergeben ist erlaubt. Wer eine veränderte Fassung veröffentlicht, muss auch deren Quellcode unter der GPL offenlegen. Für den Server in `server/` gilt die [GNU AGPL v3](server/LICENSE). Die Godot Engine hat eine eigene Lizenz (MIT).
