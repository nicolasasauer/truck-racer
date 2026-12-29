# Vermittlungsserver

Reicht Pakete zwischen zwei Spielern weiter, damit sie sich ohne gemeinsames WLAN finden. Keine Abhängigkeiten, rund 2 MB Arbeitsspeicher. Die Steuerpakete sind oben in `src/main.rs` beschrieben, `tests/vermittlung.gd` zeigt die Benutzung aus Godot.

- Testen: `cargo test`
- Bauen: `cargo build --release`
- Starten: `holzlaster-server 0.0.0.0:47110`

Gespeichert wird nichts: Räume und Adressen stehen nur im Arbeitsspeicher und verschwinden eine Minute nach dem letzten Lebenszeichen.
