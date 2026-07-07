#!/usr/bin/env bash
set -euo pipefail
POD=prometheus-prometheus-kube-prometheus-prometheus-0
q() { k3s kubectl exec -n prometheus "$POD" -c prometheus -- wget -qO- "http://localhost:9090/api/v1/query?query=$1" 2>/dev/null; }
dump() {
  echo "--- $1 ---"
  q "$2" | python3 -c '
import sys,json
d=json.load(sys.stdin).get("data",{}).get("result",[])
if not d: print("  (no data)"); sys.exit()
for r in d[:6]:
  m=r["metric"]; print("  ", {k:m[k] for k in ("k8s_app","io_cilium_app","pod") if k in m}, "=", r["value"][1])
'
}
dump "count by(k8s_app) cilium_version"            'count%20by(k8s_app)(cilium_version)'
dump "count by(io_cilium_app) operator cpu"        'count%20by(io_cilium_app)(cilium_operator_process_cpu_seconds_total)'
echo "--- does cilium_process_cpu_seconds_total exist? ---"
q 'count(cilium_process_cpu_seconds_total)' | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"]["result"];print("  series:", d[0]["value"][1] if d else 0)'
echo "--- process_cpu candidates on agent ---"
q 'group%20by(__name__)({k8s_app="cilium",__name__=~"cilium_.*cpu.*"})' | python3 -c 'import sys,json;[print("  ",r["metric"].get("__name__")) for r in json.load(sys.stdin)["data"]["result"]]'
