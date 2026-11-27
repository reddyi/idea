#!/usr/bin/env bash
# Jednorazowa instalacja nowej strony na VPS obok REDD (uruchom jako root):
#   curl -fsSL https://raw.githubusercontent.com/reddyi/idea/main/deploy/install.sh | sudo bash
# Robi: użytkownik "idea" bez sudo, kod w /srv/idea/app, usługa idea (port 7200, tylko lokalnie, twardy limit pamięci,
# niski priorytet – REDD ma pierwszeństwo), timer aktualizacji co minutę z GitHuba, blok w Caddy (HTTPS sam).
# Nie rusza /srv/redd, usług redd ani istniejących bloków Caddy. Można bezpiecznie powtarzać.
set -euo pipefail

REPO=${REPO:-https://github.com/reddyi/idea}
BRANCH=${BRANCH:-main}
DOMAIN=${DOMAIN:-idea.51-254-129-46.sslip.io}
PORT=7200
APP=/srv/idea/app

id idea >/dev/null 2>&1 || useradd --system --home /srv/idea --shell /usr/sbin/nologin idea
mkdir -p /srv/idea && chown idea: /srv/idea
if [ ! -d "$APP/.git" ]; then
  runuser -u idea -- git clone -q --branch "$BRANCH" "$REPO" "$APP"
else
  runuser -u idea -- git -C "$APP" fetch -q origin "$BRANCH"
  runuser -u idea -- git -C "$APP" reset -q --hard "origin/$BRANCH"
fi
echo "$BRANCH" >/srv/idea/branch

cat >/etc/systemd/system/idea.service <<UNIT
[Unit]
Description=Idea (nowa strona)
After=network-online.target

[Service]
User=idea
WorkingDirectory=$APP
Environment=NODE_ENV=production PORT=$PORT
ExecStart=/usr/local/bin/node server.js
Restart=always
RestartSec=3
# REDD ma pierwszeństwo (deploy/zasoby-serwera.md w repo site): twardy limit i niski priorytet.
MemoryAccounting=yes
MemoryHigh=280M
MemoryMax=320M
CPUWeight=100
IOWeight=100
TasksMax=256
# Utwardzenie: proces nie widzi reszty systemu i nie może nic zapisywać poza swoim katalogiem.
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=/srv/idea

[Install]
WantedBy=multi-user.target
UNIT

cat >/etc/systemd/system/idea-update.service <<'UNIT'
[Unit]
Description=Idea: aktualizacja z GitHuba

[Service]
Type=oneshot
ExecStart=/bin/bash /srv/idea/app/deploy/update.sh
UNIT

cat >/etc/systemd/system/idea-update.timer <<'UNIT'
[Unit]
Description=Idea: sprawdzaj GitHuba co minutę

[Timer]
OnBootSec=2min
OnUnitActiveSec=1min

[Install]
WantedBy=timers.target
UNIT

[ -x /usr/local/bin/node ] || sed -i "s#/usr/local/bin/node#$(command -v node)#" /etc/systemd/system/idea.service
systemctl daemon-reload
systemctl enable --now idea idea-update.timer
systemctl restart idea

# Blok w Caddy: dopisany na końcu, kopia + validate, przy błędzie powrót do kopii.
CF=/etc/caddy/Caddyfile
if [ -f "$CF" ] && ! grep -qE "^\s*${DOMAIN//./\\.}\s*\{" "$CF"; then
  cp -p "$CF" "$CF.idea-backup"
  printf '\n# Nowa strona (reddyi/idea)\n%s {\n    encode zstd gzip\n    header -Server\n    reverse_proxy 127.0.0.1:%s\n}\n' "$DOMAIN" "$PORT" >>"$CF"
  if caddy validate --config "$CF" --adapter caddyfile >/dev/null 2>&1 && systemctl reload caddy; then
    echo "Caddy: dopisano $DOMAIN"
  else
    cp -p "$CF.idea-backup" "$CF"; systemctl reload caddy || true
    echo "Caddy: błąd – przywrócona kopia"
  fi
fi

sleep 2
curl -fsS -m 5 "http://127.0.0.1:$PORT/health" >/dev/null && echo "OK: https://$DOMAIN" || echo "Strona nie odpowiada: journalctl -u idea -n 50"
