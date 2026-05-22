#!/bin/bash
set -eu
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
kubectl get cm loki-stack-grafana-node-exporter-dashboard -n monitoring -o json > /tmp/cm.json
python3 <<'PY'
import json
with open("/tmp/cm.json") as f:
    d = json.load(f)["data"]["homelab-node-exporter-full.json"]
print("len:", len(d))
print("node_cpu_seconds_total:", d.count("node_cpu_seconds_total"))
print("[5m] rate window count:", d.count("[5m]"))
print("$__rate_interval count:", d.count("$__rate_interval"))
print("instance=~ count:", d.count("instance=~"))
print("includeAll true:", d.count('"includeAll": true'))
print('instance=\\"$node\\" count:', d.count('instance=\\"$node\\"'))
print('instance="$node" count:', d.count('instance="$node"'))
i = d.find("CPU Busy")
print("has CPU Busy:", i >= 0)
if i >= 0:
    print(d[i - 200 : i + 50])
PY
