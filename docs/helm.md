# Managing Prometheus on Kubernetes with Helm

This uses the **kube-prometheus-stack** chart, which installs in one go:
Prometheus Operator, Prometheus, Alertmanager, Grafana, node-exporter,
kube-state-metrics, plus default dashboards and alert rules.

## How the pieces fit

| What you want                    | How it's managed                         | File                               |
|----------------------------------|------------------------------------------|------------------------------------|
| Install / upgrade the stack      | `helm upgrade --install`                 | `helm/values.yaml`                 |
| Secrets (passwords, webhooks)    | Extra values file, git-ignored           | `helm/values-secret.yaml`          |
| Your own alert rules             | `PrometheusRule` resource (kubectl)      | `helm/rules/*.yaml`                |
| Scrape your own app              | `ServiceMonitor` resource (kubectl)      | `helm/servicemonitors/*.yaml`      |
| Alert routing (Slack, email)     | `alertmanager.config` in values          | `helm/values.yaml`                 |
| Validation before merge          | GitHub Actions                           | `.github/workflows/validate.yml`   |

## Requirements

- A Kubernetes cluster and `kubectl` pointing at it
- Helm 3: https://helm.sh/docs/intro/install/
- Optional: helm-diff plugin (preview changes before upgrading)

```bash
helm plugin install https://github.com/databus23/helm-diff
```

## Workflow

### 1. Add the chart repository

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
```

### 2. Prepare secrets

```bash
cp helm/values-secret.example.yaml helm/values-secret.yaml
nano helm/values-secret.yaml
```

### 3. Preview what will be created (no cluster changes)

```bash
helm template monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring \
  -f helm/values.yaml \
  -f helm/values-secret.yaml > rendered.yaml
```

### 4. Install (or upgrade, same command)

```bash
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace \
  -f helm/values.yaml \
  -f helm/values-secret.yaml \
  --wait --timeout 10m
```

Pin a chart version for reproducible deploys:

```bash
helm search repo prometheus-community/kube-prometheus-stack --versions | head -5

helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace \
  -f helm/values.yaml \
  -f helm/values-secret.yaml \
  --version <CHART_VERSION> \
  --wait
```

### 5. Check it's running

```bash
helm status monitoring -n monitoring
kubectl get pods -n monitoring
```

### 6. Add your own alert rules and scrape targets

```bash
kubectl apply -f helm/rules/
kubectl apply -f helm/servicemonitors/
kubectl get prometheusrules,servicemonitors -n monitoring
```

Because `values.yaml` sets `ruleSelectorNilUsesHelmValues: false` and
`serviceMonitorSelectorNilUsesHelmValues: false`, Prometheus picks these up
automatically, with no special labels needed.

### 7. Open the UIs

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
```

```bash
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
```

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-alertmanager 9093:9093
```

Grafana login: `admin` / the password from `values-secret.yaml`.
If you didn't set one, read the generated password:

```bash
kubectl -n monitoring get secret monitoring-grafana \
  -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

### 8. Change config safely

Edit `helm/values.yaml`, then preview and apply:

```bash
helm diff upgrade monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring -f helm/values.yaml -f helm/values-secret.yaml
```

```bash
helm upgrade monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring -f helm/values.yaml -f helm/values-secret.yaml --wait
```

### 9. Roll back if something breaks

```bash
helm history monitoring -n monitoring
```

```bash
# Back to the previous revision
helm rollback monitoring -n monitoring --wait

# Or to a specific revision
helm rollback monitoring 3 -n monitoring --wait
```

### 10. Validate rules before committing

PrometheusRule files wrap normal Prometheus rules under `.spec`, so extract
that part and check it with promtool:

```bash
mkdir -p /tmp/rules
for f in helm/rules/*.yaml; do
  yq '.spec' "$f" > "/tmp/rules/$(basename "$f")"
done
docker run --rm -v /tmp/rules:/rules --entrypoint sh \
  prom/prometheus:latest -c 'promtool check rules /rules/*.yaml'
```

### 11. Uninstall

```bash
helm uninstall monitoring -n monitoring
```

CRDs stay installed (so your rules aren't lost by accident). To remove them too:

```bash
kubectl get crd -o name | grep monitoring.coreos.com | xargs kubectl delete
```

## Shortcut: the helper script

Every step above is wrapped in `scripts/helm.sh`:

```bash
./scripts/helm.sh repo          # add/update chart repo
./scripts/helm.sh template      # render to rendered/manifests.yaml
./scripts/helm.sh diff          # preview changes
./scripts/helm.sh deploy        # install or upgrade
./scripts/helm.sh apply-extras  # apply rules + ServiceMonitors
./scripts/helm.sh check-rules   # promtool on helm/rules/
./scripts/helm.sh status        # release + pods
./scripts/helm.sh history       # revisions
./scripts/helm.sh rollback 3    # roll back to revision 3
./scripts/helm.sh ui            # port-forward all three UIs
./scripts/helm.sh uninstall     # remove release
```

Override defaults with environment variables:

```bash
RELEASE=monitoring NAMESPACE=monitoring CHART_VERSION=<version> ./scripts/helm.sh deploy
```

## Troubleshooting

```bash
# Is Prometheus loading your rule?
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
# then open http://localhost:9090/rules

# Is your ServiceMonitor being scraped?
# open http://localhost:9090/targets

# Operator logs (rule/monitor errors show up here)
kubectl -n monitoring logs deploy/monitoring-kube-prometheus-operator

# Prometheus logs
kubectl -n monitoring logs prometheus-monitoring-kube-prometheus-prometheus-0 -c prometheus
```

Common causes when a ServiceMonitor shows no targets:
- The Service's labels don't match `spec.selector.matchLabels`
- The port **name** in the Service doesn't match `endpoints[].port`
- `namespaceSelector` points at the wrong namespace
