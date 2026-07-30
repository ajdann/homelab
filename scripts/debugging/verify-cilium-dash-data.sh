#!/usr/bin/env bash
set -euo pipefail
POD=prometheus-prometheus-kube-prometheus-prometheus-0
q() { k3s kubectl exec -n prometheus "$POD" -c prometheus -- wget -qO- "http://localhost:9090/api/v1/query?query=$1" 2>/dev/null; }
check() {
  local name="$1" expr="$2"
  n=$(q "$expr" | python3 -c 'import sys,json; print(len(json.load(sys.stdin).get("data",{}).get("result",[])))' 2>/dev/null || echo 0)
  echo "  $name -> series=$n $([ "$n" -gt 0 ] && echo OK || echo NO-DATA)"
}
echo "=== dashboard-representative queries ==="
# agent dashboard filters k8s_app="cilium"
check "agent   cilium_version{k8s_app=cilium}"            'cilium_version{k8s_app="cilium"}'
check "agent   cilium_process_cpu (k8s_app)"             'irate(cilium_process_cpu_seconds_total{k8s_app="cilium"}[5m])'
# operator dashboard filters io_cilium_app="operator"
check "oper    cilium_operator_process_cpu (io_cilium)"  'irate(cilium_operator_process_cpu_seconds_total{io_cilium_app="operator"}[5m])'
# hubble dashboard
check "hubble  rate(hubble_flows_processed_total)"        'sum(rate(hubble_flows_processed_total[5m]))by(pod)'

echo
echo "=== label presence now ==="
q 'cilium_version' | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"]["result"];print("  cilium_version has k8s_app:", "k8s_app" in (d[0]["metric"] if d else {}))'
q 'cilium_operator_process_cpu_seconds_total' | python3 -c 'import sys,json;d=json.load(sys.stdin)["data"]["result"];print("  operator has io_cilium_app:", "io_cilium_app" in (d[0]["metric"] if d else {}))'
