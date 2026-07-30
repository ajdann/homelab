#!/usr/bin/env bash
set -euo pipefail
POD=prometheus-prometheus-kube-prometheus-prometheus-0
q() { k3s kubectl exec -n prometheus "$POD" -c prometheus -- wget -qO- "http://localhost:9090/api/v1/query?query=$1" 2>/dev/null; }

echo "=== job labels present ==="
for m in cilium_version cilium_operator_process_cpu_seconds_total hubble_flows_processed_total; do
  echo "--- $m ---"
  q "count%20by%20(job)($m)" | python3 -c '
import sys,json
try:
  d=json.load(sys.stdin)
  for r in d.get("data",{}).get("result",[]):
    print("  job=%r  value=%s" % (r["metric"].get("job"), r["value"][1]))
  if not d.get("data",{}).get("result"): print("  (no data)")
except Exception as e:
  print("  err", e)
'
done

echo
echo "=== job filters referenced in dashboards ==="
cd /mnt/d/work/homelab/kubernetes/infrastructure/loki-stack/base/dashboards
grep -ohE 'job=[~]?\\?"[^"]+"' cilium-agent.json cilium-operator.json hubble.json | sort | uniq -c | head -40
