#!/bin/bash
set -eu
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
echo "=== node-exporter systemd log errors (last 20 lines) ==="
kubectl logs -n prometheus -l app.kubernetes.io/name=prometheus-node-exporter --tail=20 2>&1 | grep -i systemd || echo "(no systemd errors in last 20 lines)"
echo "=== Prometheus: node_systemd_units ==="
kubectl exec -n prometheus prometheus-prometheus-kube-prometheus-prometheus-0 -c prometheus -- \
  wget -qO- 'http://localhost:9090/api/v1/query?query=node_systemd_units{job="node-exporter"}' | head -c 500
echo
