#!/usr/bin/env bash
# Checks all production config. Needs Docker; also Helm unless SKIP_HELM=1.
# Starts no services, needs no secrets and touches no cluster.
set -euo pipefail
cd "$(dirname "$0")/.."

compose() { docker compose --env-file docker/.env.example -f docker/docker-compose.yml "$@"; }
image() { compose config --images | grep "$1"; }   # same versions as production

echo "== Compose file"
compose config --quiet

echo "== Prometheus config and alert tests"
prom="$(image prom/prometheus)"
promtool() {
  docker run --rm -e HOST_LABEL=validate -v "$PWD/docker/prometheus:/etc/prometheus:ro" \
    -w /etc/prometheus --entrypoint promtool "$prom" "$@"
}
promtool check config prometheus.yml
promtool test rules tests/node_test.yml

echo "== Alertmanager config"
docker run --rm -v "$PWD/docker/alertmanager:/cfg:ro" --entrypoint amtool \
  "$(image prom/alertmanager)" check-config /cfg/alertmanager.yml

echo "== Caddyfile"
docker run --rm -e GRAFANA_DOMAIN=grafana.example.com \
  -v "$PWD/docker/caddy:/etc/caddy:ro" "$(image caddy)" \
  caddy validate --config /etc/caddy/Caddyfile 2>&1 | tail -1

if [ "${SKIP_HELM:-}" != 1 ]; then
  echo "== Helm chart"
  kubernetes/deploy.sh render
fi
echo "All checks passed"
