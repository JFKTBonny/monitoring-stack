#!/usr/bin/env bash
# Usage: deploy.sh render | deploy
# render: write the manifests to production/rendered/ (touches no cluster)
# deploy: check, ask for confirmation, then install or upgrade
set -euo pipefail

CHART_VERSION="${CHART_VERSION:-96.11.0}"
RELEASE=monitoring
NAMESPACE=monitoring
HERE="$(cd "$(dirname "$0")" && pwd)"
VALUES="${VALUES:-$HERE/values.yaml}"
# OCI: downloads only this chart, not the index of every chart and version.
CHART=(oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack
  --version "$CHART_VERSION")

case "${1:-}" in
  render)
    mkdir -p "$HERE/../rendered"
    helm template "$RELEASE" "${CHART[@]}" -n "$NAMESPACE" -f "$VALUES" \
      > "$HERE/../rendered/manifests.yaml"
    echo "Wrote production/rendered/manifests.yaml"
    ;;

  deploy)
    if grep -vE '^[[:space:]]*#' "$VALUES" | grep -q CHANGE_ME; then
      echo "Replace these values first:" >&2
      grep -n CHANGE_ME "$VALUES" | grep -vE '^[0-9]+:[[:space:]]*#' >&2
      exit 1
    fi
    context="$(kubectl config current-context)"
    for secret in grafana-admin alertmanager-urls; do
      if ! kubectl -n "$NAMESPACE" get secret "$secret" >/dev/null; then
        echo "Cannot read secret $NAMESPACE/$secret on $context (see production/README.md)" >&2
        exit 1
      fi
    done
    read -rp "Deploy chart $CHART_VERSION to context '$context'? Type the context name: " answer
    [ "$answer" = "$context" ] || { echo "Cancelled" >&2; exit 1; }
    helm upgrade --install "$RELEASE" "${CHART[@]}" --kube-context "$context" \
      -n "$NAMESPACE" -f "$VALUES" --wait --timeout 15m
    # Helm does not wait for the pods the operator creates, so check them here.
    # Otherwise a broken Prometheus would look like a successful deploy.
    if ! kubectl --context "$context" -n "$NAMESPACE" wait --timeout=10m \
      --for=condition=Available prometheus,alertmanager --all; then
      kubectl --context "$context" -n "$NAMESPACE" get prometheus,alertmanager,pods
      echo "Not healthy yet: see the AVAILABLE column above" >&2
      exit 1
    fi
    kubectl --context "$context" -n "$NAMESPACE" get pods
    ;;

  *) sed -n '2,4p' "$0"; exit 1 ;;
esac
