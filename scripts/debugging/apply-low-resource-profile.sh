#!/bin/bash
set -eu
KUBECTL="sudo /usr/local/bin/k3s kubectl"
echo "=== Flux reconcile ==="
$KUBECTL annotate gitrepository homelab-repo -n flux-system reconcile.fluxcd.io/requestedAt="$(date +%s)" --overwrite
$KUBECTL annotate kustomization homelab -n flux-system reconcile.fluxcd.io/requestedAt="$(date +%s)" --overwrite
echo "Waiting 90s for reconciliation..."
sleep 90
echo "=== Kubescape namespace ==="
$KUBECTL get ns kubescape 2>&1 || echo "kubescape namespace gone"
$KUBECTL get pods -n kubescape 2>&1 || true
echo "=== HelmRelease status (monitoring + prometheus) ==="
$KUBECTL get helmrelease -n prometheus prometheus -o jsonpath='{.status.conditions[?(@.type=="Ready")].message}{"\n"}' 2>/dev/null || true
$KUBECTL get helmrelease -n monitoring loki-stack -o jsonpath='{.status.conditions[?(@.type=="Ready")].message}{"\n"}' 2>/dev/null || true
echo "=== Load / memory snapshot ==="
$KUBECTL exec -n prometheus prometheus-prometheus-node-exporter-kdqbr -- sh -c 'nproc; uptime; free -h | head -2' 2>/dev/null || true
