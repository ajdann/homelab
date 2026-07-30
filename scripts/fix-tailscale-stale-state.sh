#!/usr/bin/env bash
# Reset stale in-cluster Tailscale operator/proxy state after tailnet devices were
# pruned externally (bootstrap re-run, tailscale-prune-devices.sh, etc.).
# Symptom: proxy logs show "PollNetMap: initial fetch failed 404: node not found".
set -euo pipefail

KUBECTL="${KUBECTL:-k3s kubectl}"
NS="${TAILSCALE_NS:-tailscale}"

echo "Deleting operator state secret..."
$KUBECTL delete secret operator -n "$NS" --ignore-not-found

echo "Deleting proxy state secrets (ts-*)..."
mapfile -t ts_secrets < <($KUBECTL get secret -n "$NS" -o name | grep -E '^secret/ts-' || true)
if ((${#ts_secrets[@]})); then
  $KUBECTL delete -n "$NS" "${ts_secrets[@]}"
fi

echo "Restarting operator..."
$KUBECTL rollout restart "deployment/operator" -n "$NS"
$KUBECTL rollout status "deployment/operator" -n "$NS" --timeout=120s

echo "Recycling proxy pods..."
mapfile -t ts_pods < <($KUBECTL get pods -n "$NS" -o name | grep -E '^pod/ts-' || true)
if ((${#ts_pods[@]})); then
  $KUBECTL delete -n "$NS" "${ts_pods[@]}" --ignore-not-found
fi

echo "Done. Wait ~60s then: make healthcheck"
