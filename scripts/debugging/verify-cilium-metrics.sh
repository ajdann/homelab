#!/usr/bin/env bash
set -euo pipefail
echo "=== Pod/ServiceMonitors ==="
k3s kubectl get podmonitor,servicemonitor -n kube-system | grep -iE 'cilium|hubble' || echo "  (none yet)"

echo
echo "=== Grafana dashboard ConfigMap ==="
k3s kubectl get cm -n monitoring loki-stack-grafana-cilium-dashboard -o name 2>/dev/null || echo "  (not yet)"

echo
echo "=== Prometheus targets (cilium/hubble) ==="
POD=prometheus-prometheus-kube-prometheus-prometheus-0
k3s kubectl exec -n prometheus "$POD" -c prometheus -- \
  wget -qO- 'http://localhost:9090/api/v1/targets?state=active' 2>/dev/null \
| python3 -c '
import sys, json
d = json.load(sys.stdin)
seen = {}
for t in d.get("data", {}).get("activeTargets", []):
    job = t.get("labels", {}).get("job", "?")
    pool = t.get("scrapePool", "")
    if "cilium" in (job+pool).lower() or "hubble" in (job+pool).lower():
        seen.setdefault((pool, t.get("health")), 0)
        seen[(pool, t.get("health"))] += 1
if not seen:
    print("  no cilium/hubble targets yet")
for (pool, health), n in sorted(seen.items()):
    print("  %-45s %-8s x%d" % (pool, health, n))
'

echo
echo "=== Sample metric presence ==="
k3s kubectl exec -n prometheus "$POD" -c prometheus -- sh -c '
for q in cilium_version hubble_flows_processed_total cilium_operator_process_cpu_seconds_total; do
  c=$(wget -qO- "http://localhost:9090/api/v1/query?query=$q" | grep -o "\"result\":\[.*\]" | grep -c "metric" || true)
  echo "  $q present=$([ "$c" -gt 0 ] && echo yes || echo no)"
done
'
