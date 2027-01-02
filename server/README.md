# Vermittlungsserver

Reicht Pakete zwischen zwei Spielern weiter, damit sie sich ohne gemeinsames WLAN finden. Apps kommen per UDP, Browser per WebSocket, beide können zusammen fahren. Keine Abhängigkeiten, wenige MB Arbeitsspeicher. Die Steuerpakete sind oben in `src/main.rs` beschrieben, `tests/vermittlung.gd` zeigt die Benutzung aus Godot.

- Testen: `cargo test`
- Bauen: `cargo build --release`
- Starten: `holzlaster-server 0.0.0.0:47110 127.0.0.1:47112` (UDP für Apps, WebSocket für Browser)

Gespeichert wird nichts: Räume und Adressen stehen nur im Arbeitsspeicher und verschwinden eine Minute nach dem letzten Lebenszeichen.

Gegen Missbrauch gibt es Grenzen je Anschluss (IPv4-Adresse oder IPv6-/64): 20 Räume, 20 Browser-Leitungen, 30 Anfragen je Minute. Sind alle 500 Räume belegt, weichen solche, die nie ein Gastgeber übernommen hat, denn mit gefälschtem Absender kommt niemand an den Schlüssel. Gegen eine große Datenflut hilft nur der Schutz des Anbieters.

## Auf dem VPS einrichten

Kleinster VPS genügt (x86_64, Debian oder Ubuntu, eigene IPv4-Adresse). Als root:

```bash
curl -fLO https://raw.githubusercontent.com/nicolasasauer/truck-racer/main/server/einrichten.sh
bash einrichten.sh
```

Dasselbe Skript aktualisiert ihn später. Für die Browser richtet es außerdem [Caddy](https://caddyserver.com) ein, das sich selbst um das TLS-Zertifikat kümmert. Läuft auf Port 80 oder 443 schon ein anderer Webserver, lässt es ihn in Ruhe und sagt, was dort einzutragen ist.

Offen sein müssen UDP 47110 sowie TCP 80 und 443, auch in der Firewall des Anbieters. Außerdem einen DNS-Eintrag vom Typ A für `truckracer.nicolas-iot.eu` auf die IP des VPS setzen, bei Cloudflare mit **grauer Wolke (DNS only)**: Durch die orange Wolke kommt kein UDP. Der Name steht in `scripts/net.gd`.

## Lizenz

[GNU AGPL v3](LICENSE): Wer eine veränderte Fassung öffentlich betreibt, muss deren Quellcode zugänglich machen.
