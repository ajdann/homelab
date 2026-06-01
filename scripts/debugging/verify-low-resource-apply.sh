#!/bin/bash
set - wait
KUBECTL="sudo /usr/local/bin/k3s kubectl"
echo "=== Kubescape ==="
$KUBECTL get ns kubescape 2>&1 || echo "namespace absent"
$KUBECTL get pods -n kubescape 2>&1 || true
echo "=== HelmReleases ==="
$KUBECTL get helmrelease -A 2>/dev/null | grep -E 'NAME|kubescape|prometheus|loki-stack|falco' || true
echo "=== Flux homelab ==="
$KUBECTL get kustomization homelab -n flux-system 2>/dev/null || true
echo "=== Node load ==="
$KUBECTL exec -n prometheus deploy/prometheus-prometheus-node-exporter -- sh -c 'nproc; uptime' 2>/dev/null || \
  $KUBECTL exec -n prometheus prometheus-prometheus-node-exporter-kdqbr -- sh -c 'nproc; uptime' 2>/dev/null || true
