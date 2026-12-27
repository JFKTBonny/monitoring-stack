#!/usr/bin/env bash
# Backs up Grafana (users, settings, hand-made dashboards) and Caddy's
# certificates. Grafana stops for a few seconds, because copying a live SQLite
# database can produce a corrupt backup. Metrics are not included.
# Usage: backup.sh [destination]   (default: production/backups)
set -euo pipefail
umask 077   # the archives contain password hashes and private keys

DEST="${1:-$(cd "$(dirname "$0")/.." && pwd)/backups}"
mkdir -p "$DEST"
DEST="$(cd "$DEST" && pwd)"
cd "$(dirname "$0")/../docker"
STAMP="$(date +%Y%m%d-%H%M%S)"

grafana="$(docker compose ps -q grafana)"
caddy="$(docker compose ps -q caddy)"
if [ -z "$grafana" ] || [ -z "$caddy" ]; then
  echo "The stack is not running" >&2
  exit 1
fi

save() {   # container, path, name: only complete archives get the final name
  docker cp "$1:$2" - | gzip > "$DEST/$3-$STAMP.tar.gz.partial"
  mv "$DEST/$3-$STAMP.tar.gz.partial" "$DEST/$3-$STAMP.tar.gz"
}

trap 'docker start "$grafana" >/dev/null' EXIT
docker stop "$grafana" >/dev/null
save "$grafana" /var/lib/grafana grafana
save "$caddy" /data caddy
echo "Saved to $DEST. Copy it to another machine: a backup on this disk dies with it."
