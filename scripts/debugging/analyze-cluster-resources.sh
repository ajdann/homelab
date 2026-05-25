#!/bin/bash
set -eu
KUBECTL="sudo /usr/local/bin/k3s kubectl"
PROM="$KUBECTL exec -n prometheus prometheus-prometheus-kube-prometheus-prometheus-0 -c prometheus -- wget -qO-"

query() {
  local q="$1"
  $PROM "http://127.0.0.1:9090/api/v1/query?query=$(python3 -c "import urllib.parse; print(urllib.parse.quote('''$q'''))")" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); r=d.get('data',{}).get('result',[]); 
for x in r[:20]:
 m=x.get('metric',{}); v=x['value'][1]; lbl=' '.join(f\"{k}={v2}\" for k,v2 in m.items() if k not in ('__name__',)); print(f\"{x['metric'].get('__name__','?')} {lbl} => {v}\")"
}

echo "=== Node / host ==="
query 'count(count(node_cpu_seconds_total{job="node-exporter"}) by (cpu))'
query 'node_load1{job="node-exporter"}'
query 'node_load5{job="node-exporter"}'
query 'node_load15{job="node-exporter"}'
query 'scalar(node_load1{job="node-exporter"}) * 100 / count(count(node_cpu_seconds_total{job="node-exporter"}) by (cpu))'
query '100 - (avg by(instance) (rate(node_cpu_seconds_total{job="node-exporter",mode="idle"}[5m])) * 100)'
query '(1 - (node_memory_MemAvailable_bytes{job="node-exporter"} / node_memory_MemTotal_bytes{job="node-exporter"})) * 100'
query 'node_memory_MemTotal_bytes{job="node-exporter"}'
query 'node_memory_MemAvailable_bytes{job="node-exporter"}'

echo "=== CPU by mode (% of one core, 5m avg) ==="
query 'avg by (mode) (rate(node_cpu_seconds_total{job="node-exporter"}[5m])) * 100'

echo "=== Disk I/O pressure ==="
query 'rate(node_pressure_io_waiting_seconds_total{job="node-exporter"}[5m])'
query 'rate(node_pressure_cpu_waiting_seconds_total{job="node-exporter"}[5m])'

query 'topk(15, sum by (namespace,pod,container) (rate(container_cpu_usage_seconds_total{container!="",container!="POD"}[5m])))'

echo "=== Top memory by container ==="
query 'topk(15, sum by (namespace,pod,container) (container_memory_working_set_bytes{container!="",container!="POD"}))'

echo "=== kube-state: pod counts ==="
query 'count by (namespace) (kube_pod_info)'

echo "=== Host uptime ==="
$KUBECTL exec -n prometheus prometheus-prometheus-node-exporter-kdqbr -- sh -c 'nproc; uptime; free -h' 2>/dev/null || true

echo "=== kubectl top ==="
$KUBECTL top nodes 2>/dev/null || echo "metrics-server unavailable"
$KUBECTL top pods -A --sort-by=cpu 2>/dev/null | head -20 || true
$KUBECTL top pods -A --sort-by=memory 2>/dev/null | head -20 || true
