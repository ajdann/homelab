#!/usr/bin/env bash
set -euo pipefail
POD=prometheus-prometheus-kube-prometheus-prometheus-0
q() { k3s kubectl exec -n prometheus "$POD" -c prometheus -- wget -qO- "http://localhost:9090/api/v1/query?query=$1" 2>/dev/null; }
show() {
  echo "--- $1 ---"
  q "$1" | python3 -c '
import sys,json
d=json.load(sys.stdin)
res=d.get("data",{}).get("result",[])
if not res: print("  (no data)"); sys.exit()
print("  labels:", sorted(res[0]["metric"].keys()))
'
}
show "cilium_version"
show "cilium_operator_process_cpu_seconds_total"
show "hubble_flows_processed_total"
