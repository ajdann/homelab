#!/bin/bash
set -eu
KUBECONFIG=/etc/rancher/k3s/k3s.yaml
export KUBECONFIG
POD=prometheus-prometheus-kube-prometheus-prometheus-0
NS=prometheus
q() {
  kubectl exec -n "$NS" "$POD" -c prometheus -- \
    wget -qO- "http://localhost:9090/api/v1/query?query=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$1'''))")"
}
echo "=== node_cpu series count (idle, job=node-exporter, instance=10.0.2.15:9100) ==="
q 'count(node_cpu_seconds_total{mode="idle",job="node-exporter",instance="10.0.2.15:9100"})'
echo
echo "=== CPU busy instant rate[5m] ==="
q '100 * (1 - avg(rate(node_cpu_seconds_total{mode="idle",instance="10.0.2.15:9100",job="node-exporter"}[5m])))'
echo
echo "=== CPU busy instant rate[30s] (empty = Grafana N/A) ==="
q '100 * (1 - avg(rate(node_cpu_seconds_total{mode="idle",instance="10.0.2.15:9100",job="node-exporter"}[30s])))'
echo
echo "=== CPU busy instant rate[2m] ==="
q '100 * (1 - avg(rate(node_cpu_seconds_total{mode="idle",instance="10.0.2.15:9100",job="node-exporter"}[2m])))'
echo
echo "=== duplicate jobs for same instance ==="
q 'count by (job) (node_cpu_seconds_total{instance="10.0.2.15:9100"})'
