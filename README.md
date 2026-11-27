# Idea – nowa strona

Działa na VPS obok REDD. Aktualizuje się sama: serwer co minutę sprawdza gałąź `main` tego repo (timer systemd, **bez GitHub Actions**).
Zmiana w `main` → po ok. minucie na stronie. Jeśli nowa wersja nie wstanie, serwer sam wraca do poprzedniej.

- Pliki strony: `public/`, serwer: `server.js` (port 7200, tylko lokalnie, za Caddy z HTTPS).
- Adres: https://idea.51-254-129-46.sslip.io (własną domenę można dodać później).
- Jednorazowa instalacja (Termius, jako root):
  `curl -fsSL https://raw.githubusercontent.com/reddyi/idea/main/deploy/install.sh | sudo bash`
- Logi: `journalctl -u idea -n 50`, `journalctl -t idea-update -n 20`.
