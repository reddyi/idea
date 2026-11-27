#!/usr/bin/env bash
# Co minutę (idea-update.timer): nowa wersja z GitHuba -> restart -> sprawdzenie /health; błąd = powrót do poprzedniej.
set -euo pipefail
APP=/srv/idea/app
BRANCH=$(cat /srv/idea/branch 2>/dev/null || echo main)
BAD=/srv/idea/.bad-commit
as_idea() { runuser -u idea -- env HOME=/srv/idea "$@"; }
say() { logger -t idea-update "$*"; }

cd "$APP"
as_idea git fetch -q origin "$BRANCH"
old=$(as_idea git rev-parse HEAD)
new=$(as_idea git rev-parse "origin/$BRANCH")
[ "$old" = "$new" ] && exit 0
[ -f "$BAD" ] && [ "$(cat "$BAD")" = "$new" ] && exit 0

as_idea git reset -q --hard "$new"
if ! as_idea git diff --quiet "$old" "$new" -- package-lock.json 2>/dev/null && [ -f package-lock.json ]; then
  as_idea npm ci --omit=dev --no-audit --no-fund --loglevel=error || { as_idea git reset -q --hard "$old"; say "npm ci nie powiodło się"; exit 1; }
fi
if ! as_idea git diff --quiet "$old" "$new" -- deploy/install.sh; then bash deploy/install.sh >/srv/idea/last-install.log 2>&1 || say "install.sh: błąd (log /srv/idea/last-install.log)"; fi

systemctl restart idea
for _ in $(seq 1 15); do
  if curl -fsS -m 3 http://127.0.0.1:7200/health >/dev/null 2>&1; then rm -f "$BAD"; say "wdrożono ${new:0:7}"; exit 0; fi
  sleep 2
done
echo "$new" >"$BAD"
as_idea git reset -q --hard "$old"
systemctl restart idea
say "${new:0:7} nie wstało – wracam do ${old:0:7}"
exit 1
