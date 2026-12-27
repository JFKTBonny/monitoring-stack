# Monitoring Stack

Prometheus + Grafana monitoring in two flavours:

- **Docker Compose**: for a single Linux server
- **Helm (kube-prometheus-stack)**: for Kubernetes

Plus a standalone health-check script and CI validation.

## Repository layout

```text
monitoring-stack/
├── README.md
├── .gitignore
├── .env.example                       # Grafana credentials (Docker)
├── docker-compose.yml                 # Prometheus, Node Exporter, Grafana
├── prometheus/
│   ├── prometheus.yml                 # scrape config
│   └── alerts.yml                     # alert rules
├── grafana/
│   └── provisioning/datasources/
│       └── datasources.yml             # auto-connects Grafana to Prometheus
├── helm/
│   ├── values.yaml                    # kube-prometheus-stack settings
│   ├── values-secret.example.yaml     # copy to values-secret.yaml (git-ignored)
│   ├── rules/
│   │   └── node-alerts.yaml           # PrometheusRule
│   └── servicemonitors/
│       └── example-app.yaml           # ServiceMonitor for your app
├── scripts/
│   ├── healthcheck.sh                 # cron-based checks, no dependencies
│   └── helm.sh                        # Helm workflow helper
├── docs/
│   ├── helm.md                        # Kubernetes / Helm guide
│   └── promql-cheatsheet.md
└── .github/workflows/
    └── validate.yml                   # promtool + helm template in CI
```

---

## Option A: Docker Compose (single server)

### Requirements

- Docker and Docker Compose

### Start

```bash
cp .env.example .env
nano .env
docker compose up -d
```

### Access

| Service       | URL                           |
| ------------- | ----------------------------- |
| Prometheus    | http://localhost:9090         |
| Grafana       | http://localhost:3000         |
| Node Exporter | http://localhost:9100/metrics |

### Dashboards

Grafana → Dashboards → New → Import → ID `1860` (Node Exporter Full).

### Reload Prometheus after editing config (no restart)

```bash
curl -X POST http://localhost:9090/-/reload
```

### Validate config

```bash
docker run --rm -v "$PWD/prometheus:/cfg" --entrypoint promtool prom/prometheus:latest check config /cfg/prometheus.yml
```

---

## Option B: Kubernetes with Helm

### Requirements

- Kubernetes cluster, `kubectl`, Helm 3

### Deploy

```bash
cp helm/values-secret.example.yaml helm/values-secret.yaml
nano helm/values-secret.yaml

./scripts/helm.sh repo
./scripts/helm.sh deploy
./scripts/helm.sh apply-extras
./scripts/helm.sh ui
```

Full step-by-step (install, diff, upgrade, rollback, troubleshooting): **[docs/helm.md](docs/helm.md)**

---

## Health-check script (optional, no Docker)

```bash
sudo cp scripts/healthcheck.sh /usr/local/bin/
sudo chmod +x /usr/local/bin/healthcheck.sh
(crontab -l 2>/dev/null; echo "*/5 * * * * /usr/local/bin/healthcheck.sh") | crontab -
```

## Alerts included

| Alert        | Condition               | Severity |
| ------------ | ----------------------- | -------- |
| InstanceDown | target unreachable 1m   | critical |
| HighCPU      | CPU > 85% for 5m        | warning  |
| HighMemory   | memory > 90% for 5m     | warning  |
| LowDiskSpace | free disk < 10% for 10m | critical |

The Helm setup also ships the chart's default Kubernetes alerts.

## CI

Every push and pull request runs `.github/workflows/validate.yml`:

- `promtool check config` and `check rules` on the Docker config
- `docker compose config` syntax check
- `helm template` with `helm/values.yaml`
- `promtool check rules` on the Helm PrometheusRules
- `shellcheck` on scripts
- `production/scripts/validate.sh`: production config, alert tests and Helm render

## Push to GitHub

```bash
git init
git add .
git commit -m "Initial monitoring stack"
git branch -M main
git remote add origin https://github.com/<your-username>/monitoring-stack.git
git push -u origin main
```
