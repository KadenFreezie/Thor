#!/usr/bin/env bash
# Installs or updates Thor's scores server on Ubuntu 22.04 or later:
#   sudo ./install.sh                       the server by itself, on 127.0.0.1:8377
#                                           Use this one at home, with a Cloudflare Tunnel: see README.md.
#   sudo ./install.sh scores.example.com    and Caddy in front of it, for HTTPS. For a rented server only, because
#                                           the domain then shows everyone the server's address.
set -euo pipefail
cd "$(dirname "$0")"
domain=${1:-}
[ "$(id -u)" = 0 ] || { echo "Run it with sudo."; exit 1; }
[ -z "$domain" ] || [[ $domain =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?\.[A-Za-z]{2,}$ ]] || { echo "That isn't a domain: $domain"; exit 1; }
python3 -c 'import sys, zoneinfo; zoneinfo.ZoneInfo("America/New_York"); sys.exit(sys.version_info < (3, 9))' 2>/dev/null \
  || { apt-get update -qq; apt-get install -y -qq python3 tzdata; }

install -d -m 755 /opt/thor-scores
install -m 644 thor_scores.py /opt/thor-scores/thor_scores.py
install -m 755 thor-scores-notice /usr/local/bin/thor-scores-notice
install -m 755 thor-scores-update /usr/local/bin/thor-scores-update
install -m 644 thor-scores.service thor-scores-update.service thor-scores-update.timer /etc/systemd/system/
rm -f /opt/thor-scores/thor_scores.py.refused
# The service is kept off the home network. Its DNS server may be there, though.
dns=$(awk '$1 == "nameserver" && $2 !~ /^127\./ && $2 != "::1" { sub(/%.*/, "", $2); print $2 }' /etc/resolv.conf | xargs)
install -d /etc/systemd/system/thor-scores.service.d
if [ -n "$dns" ]; then printf '[Service]\nIPAddressAllow=%s\n' "$dns" > /etc/systemd/system/thor-scores.service.d/dns.conf
else rm -f /etc/systemd/system/thor-scores.service.d/dns.conf; fi
if [ ! -e /etc/thor-scores.env ]; then
  install -m 600 /dev/null /etc/thor-scores.env
  cat > /etc/thor-scores.env <<'ENV'
# Your key from TheSportsDB. 123 is the free one: 3 games per sport and day, for trying things out only.
SPORTSDB_KEY=123
# Where it answers. Leave it at 127.0.0.1 with Caddy, nginx or a tunnel in front.
LISTEN=127.0.0.1:8377
# Requests per minute. Empty is 80 of the paid plan's 100, or 20 of the free key's 30.
CALLS_PER_MINUTE=
ENV
fi
systemctl daemon-reload
systemctl enable -q thor-scores
systemctl restart thor-scores
systemctl enable -q --now thor-scores-update.timer

port=$(sed -n 's/^LISTEN=.*:\([0-9]*\)$/\1/p' /etc/thor-scores.env); port=${port:-8377}
for _ in $(seq 20); do
  if status=$(python3 -c "import urllib.request as u; print(u.urlopen('http://127.0.0.1:$port/status', timeout=3).read().decode())" 2>/dev/null); then break; fi
  sleep 1
done
[ -n "${status:-}" ] || { echo "It doesn't answer. See: journalctl -u thor-scores -n 50"; exit 1; }
echo "Running: $status"

[ -n "$domain" ] || { echo "Installed. It answers this machine only. Next: a Cloudflare Tunnel to http://127.0.0.1:$port, see README.md."; exit 0; }
site="$domain {
    reverse_proxy 127.0.0.1:$port
}"
if systemctl is-active -q caddy; then
  if grep -qF "$domain" /etc/caddy/Caddyfile; then
    echo "Caddy knows $domain already."
  else
    cp /etc/caddy/Caddyfile "/etc/caddy/Caddyfile.before-thor"
    printf '\n%s\n' "$site" >> /etc/caddy/Caddyfile
    if caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile > /dev/null 2>&1; then systemctl reload caddy; else
      cp /etc/caddy/Caddyfile.before-thor /etc/caddy/Caddyfile
      echo "Caddy didn't accept it, so its file is as before. Add this yourself:"; echo "$site"; exit 1
    fi
  fi
elif [ -n "$(ss -Hltn 'sport = :443')" ]; then
  echo "Something else has port 443, so nothing was changed there. Point $domain in it to http://127.0.0.1:$port. See README.md."
  exit 0
else
  apt-get install -y -qq caddy || { echo "Ubuntu has no Caddy here. See https://caddyserver.com/docs/install, then run this again."; exit 1; }
  cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.before-thor 2>/dev/null || true
  printf '%s\n' "$site" > /etc/caddy/Caddyfile
  systemctl enable -q caddy
  systemctl restart caddy
fi
echo "Ready at https://$domain once its DNS points here and ports 80 and 443 are open."
