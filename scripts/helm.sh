#!/usr/bin/env bash
# Helper for managing kube-prometheus-stack with Helm.
# Usage: ./scripts/helm.sh <command>
#
# Commands:
#   repo          Add / update the prometheus-community Helm repo
#   template      Render manifests locally into ./rendered (no cluster changes)
#   diff          Show what an upgrade would change (needs helm-diff plugin)
#   deploy        Install or upgrade the stack (idempotent)
#   apply-extras  Apply custom PrometheusRules and ServiceMonitors
#   check-rules   Validate custom PrometheusRules with promtool (via Docker)
#   status        Show release status and pods
#   history       Show release revisions
#   rollback [N]  Roll back to revision N (default: previous)
#   ui            Port-forward Prometheus, Grafana and Alertmanager
#   uninstall     Remove the release (CRDs are kept)

set -euo pipefail

RELEASE="${RELEASE:-monitoring}"
NAMESPACE="${NAMESPACE:-monitoring}"
CHART="prometheus-community/kube-prometheus-stack"
CHART_VERSION="${CHART_VERSION:-}"        # e.g. CHART_VERSION=65.1.0 to pin
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VALUES="$ROOT/helm/values.yaml"
SECRET_VALUES="$ROOT/helm/values-secret.yaml"

values_args() {
  local args=(-f "$VALUES")
  [ -f "$SECRET_VALUES" ] && args+=(-f "$SECRET_VALUES")
  echo "${args[@]}"
}

version_args() {
  if [ -n "$CHART_VERSION" ]; then
    echo "--version $CHART_VERSION"
  fi
}

case "${1:-}" in
  repo)
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts 2>/dev/null || true
    helm repo update
    helm search repo "$CHART" --versions | head -5
    ;;

  template)
    mkdir -p "$ROOT/rendered"
    # shellcheck disable=SC2046
    helm template "$RELEASE" "$CHART" -n "$NAMESPACE" $(values_args) $(version_args) \
      > "$ROOT/rendered/manifests.yaml"
    echo "Rendered to rendered/manifests.yaml"
    ;;

  diff)
    # Install once with: helm plugin install https://github.com/databus23/helm-diff
    # shellcheck disable=SC2046
    helm diff upgrade "$RELEASE" "$CHART" -n "$NAMESPACE" $(values_args) $(version_args)
    ;;

  deploy)
    # shellcheck disable=SC2046
    helm upgrade --install "$RELEASE" "$CHART" \
      -n "$NAMESPACE" --create-namespace \
      $(values_args) $(version_args) \
      --wait --timeout 10m
    ;;

  apply-extras)
    kubectl apply -f "$ROOT/helm/rules/"
    kubectl apply -f "$ROOT/helm/servicemonitors/"
    kubectl get prometheusrules,servicemonitors -n "$NAMESPACE"
    ;;

  check-rules)
    TMP="$(mktemp -d)"
    chmod 755 "$TMP"   # the container runs as another user
    for f in "$ROOT"/helm/rules/*.yaml; do
      yq '.spec' "$f" > "$TMP/$(basename "$f")"
    done
    docker run --rm -v "$TMP:/rules" --entrypoint sh prom/prometheus:latest \
      -c 'promtool check rules /rules/*.yaml'
    rm -rf "$TMP"
    ;;

  status)
    helm status "$RELEASE" -n "$NAMESPACE"
    kubectl get pods -n "$NAMESPACE"
    ;;

  history)
    helm history "$RELEASE" -n "$NAMESPACE"
    ;;

  rollback)
    if [ -n "${2:-}" ]; then
      helm rollback "$RELEASE" "$2" -n "$NAMESPACE" --wait
    else
      helm rollback "$RELEASE" -n "$NAMESPACE" --wait
    fi
    ;;

  ui)
    echo "Prometheus:   http://localhost:9090"
    echo "Grafana:      http://localhost:3000"
    echo "Alertmanager: http://localhost:9093"
    echo "Ctrl+C to stop."
    kubectl -n "$NAMESPACE" port-forward svc/"$RELEASE"-kube-prometheus-prometheus 9090:9090 &
    kubectl -n "$NAMESPACE" port-forward svc/"$RELEASE"-grafana 3000:80 &
    kubectl -n "$NAMESPACE" port-forward svc/"$RELEASE"-kube-prometheus-alertmanager 9093:9093 &
    trap 'kill $(jobs -p)' INT TERM
    wait
    ;;

  uninstall)
    helm uninstall "$RELEASE" -n "$NAMESPACE"
    echo "CRDs are kept. To remove them too:"
    echo "  kubectl get crd -o name | grep monitoring.coreos.com | xargs kubectl delete"
    ;;

  *)
    sed -n '2,17p' "$0"
    exit 1
    ;;
esac
