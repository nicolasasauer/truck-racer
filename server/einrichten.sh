#!/usr/bin/env bash
# Richtet den Vermittlungsserver auf einem VPS ein oder aktualisiert ihn (Debian/Ubuntu, x86_64).
# Als root:  bash einrichten.sh
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Bitte als root ausführen (sudo bash einrichten.sh)"; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "Fertig gebaut gibt es den Server nur für x86_64. Sonst: cargo build --release"; exit 1; }
PORT=47110
WEB=127.0.0.1:47112              # WebSocket für Browser, nur lokal: TLS macht Caddy davor
NAME=truckracer.nicolas-iot.eu   # wie in scripts/net.gd
URL=https://github.com/nicolasasauer/truck-racer/releases/latest/download/holzlaster-server
NEU=$(mktemp); trap 'rm -f "${NEU:?}" "${ALT:-}"' EXIT
curl -fL --retry 3 -o "$NEU" "$URL"
install -m 755 "$NEU" /usr/local/bin/holzlaster-server
cat > /etc/systemd/system/holzlaster.service <<S
[Unit]
Description=Holzlaster Rallye Vermittlungsserver
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/local/bin/holzlaster-server 0.0.0.0:$PORT $WEB
Restart=always
RestartSec=2
# Eigener Nutzer ohne Rechte, sieht vom System so wenig wie möglich
DynamicUser=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
NoNewPrivileges=yes
CapabilityBoundingSet=
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
MemoryMax=64M

[Install]
WantedBy=multi-user.target
S
systemctl daemon-reload
systemctl enable holzlaster
systemctl restart holzlaster
if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then ufw allow $PORT/udp; fi
sleep 1; systemctl --no-pager --lines=3 status holzlaster
echo "Läuft auf UDP-Port $PORT. Falls dein Anbieter eine eigene Firewall hat, den Port auch dort freigeben."

# Ab hier der Zugang für Browser: wss://$NAME → Caddy → $WEB
von_hand() {
	echo; echo "ACHTUNG: $1"
	echo "App gegen App läuft, mit Browsern noch nicht. Richte in deinem Webserver für https://$NAME"
	echo "eine Weiterleitung mit WebSocket-Unterstützung auf http://$WEB ein und setze X-Forwarded-For."
	exit 0
}
if ! command -v caddy >/dev/null; then
	if ss -Hltn '( sport = :443 or sport = :80 )' | grep -q .; then von_hand "Auf Port 80 oder 443 läuft schon ein anderer Webserver."; fi
	{ apt-get update -q && apt-get install -yq caddy; } || von_hand "Caddy ließ sich nicht installieren (https://caddyserver.com/docs/install)."
fi
C=/etc/caddy/Caddyfile
[ -f $C ] || von_hand "Caddy ist da, aber ohne $C."
printf '%s {\n\treverse_proxy %s\n}\n' "$NAME" "$WEB" > /etc/caddy/holzlaster.caddy
ALT=$(mktemp); cp $C "$ALT"
if ! grep -q '^import /etc/caddy/holzlaster.caddy$' $C; then
	printf '\nimport /etc/caddy/holzlaster.caddy\n' >> $C
fi
if ! caddy validate --config $C --adapter caddyfile >/dev/null 2>&1; then
	cat "$ALT" > $C
	von_hand "Die Caddy-Einstellungen passen nicht zusammen, ich habe sie unverändert gelassen."
fi
systemctl enable --now caddy
systemctl reload caddy
if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then ufw allow 80,443/tcp; fi
for i in $(seq 20); do   # das Zertifikat braucht beim ersten Mal ein paar Sekunden
	if curl -s --max-time 5 "https://$NAME/" | grep -q Holzlaster-Server; then echo "Browser kommen über wss://$NAME herein. Fertig."; exit 0; fi
	sleep 3
done
von_hand "https://$NAME antwortet noch nicht. Zeigt der DNS-Eintrag hierher (graue Wolke), sind die TCP-Ports 80 und 443 auch beim Anbieter offen? Details: journalctl -u caddy"
