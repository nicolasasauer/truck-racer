# Vermittlungsserver

Reicht Pakete zwischen zwei Spielern weiter, damit sie sich ohne gemeinsames WLAN finden. Keine Abhängigkeiten, rund 2 MB Arbeitsspeicher. Die Steuerpakete sind oben in `src/main.rs` beschrieben, `tests/vermittlung.gd` zeigt die Benutzung aus Godot.

- Testen: `cargo test`
- Bauen: `cargo build --release`
- Starten: `holzlaster-server 0.0.0.0:47110`

Gespeichert wird nichts: Räume und Adressen stehen nur im Arbeitsspeicher und verschwinden eine Minute nach dem letzten Lebenszeichen.

## Auf dem VPS einrichten

Kleinster VPS genügt (x86_64, Debian oder Ubuntu, eigene IPv4-Adresse). Als root:

```bash
curl -fLO https://raw.githubusercontent.com/nicolasasauer/truck-racer/main/server/einrichten.sh
bash einrichten.sh
```

Dasselbe Skript aktualisiert ihn später. Danach einen DNS-Eintrag vom Typ A für `truckracer.nicolas-iot.eu` auf die IP des VPS setzen, bei Cloudflare mit **grauer Wolke (DNS only)**: Durch die orange Wolke kommt kein UDP. Der Name steht in `scripts/net.gd`.

## Lizenz

[GNU AGPL v3](LICENSE): Wer eine veränderte Fassung öffentlich betreibt, muss deren Quellcode zugänglich machen.
