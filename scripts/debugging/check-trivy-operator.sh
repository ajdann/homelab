#!/usr/bin/env bash
# Quick health check for Trivy Operator (CIS compliance + metrics).
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KUBECONFIG="${KUBECONFIG:-${REPO_ROOT}/secrets/kubeconfig-tailscale}"
export KUBECONFIG

if [[ ! -f "${KUBECONFIG}" ]]; then
  echo "[fail] Kubeconfig not found: ${KUBECONFIG}"
  exit 1
fi

echo "=== Trivy Operator pods (trivy-system) ==="
kubectl get pods -n trivy-system -o wide

echo ""
echo "=== ClusterComplianceReport ==="
kubectl get clustercompliancereport 2>/dev/null || echo "(none yet — operator may still be scanning)"

echo ""
echo "=== ServiceMonitor ==="
kubectl get servicemonitor -n trivy-system 2>/dev/null || true

echo ""
echo "=== Sample Prometheus metrics (via port-forward not required if Grafana works) ==="
echo "Query in Grafana/Prometheus: trivy_cluster_compliance"
