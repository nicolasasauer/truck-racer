#!/usr/bin/env bash
# Richtet den Vermittlungsserver auf einem VPS ein oder aktualisiert ihn (Debian/Ubuntu, x86_64).
# Als root:  bash einrichten.sh
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Bitte als root ausführen (sudo bash einrichten.sh)"; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "Fertig gebaut gibt es den Server nur für x86_64. Sonst: cargo build --release"; exit 1; }
PORT=47110
URL=https://github.com/nicolasasauer/truck-racer/releases/latest/download/holzlaster-server
NEU=$(mktemp); trap 'rm -f "${NEU:?}"' EXIT
curl -fL --retry 3 -o "$NEU" "$URL"
install -m 755 "$NEU" /usr/local/bin/holzlaster-server
cat > /etc/systemd/system/holzlaster.service <<S
[Unit]
Description=Holzlaster Rallye Vermittlungsserver
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/local/bin/holzlaster-server 0.0.0.0:$PORT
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
