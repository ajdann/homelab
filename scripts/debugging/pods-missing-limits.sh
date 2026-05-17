#!/usr/bin/env bash
# List pods with any container/initContainer missing CPU/memory requests or limits.
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
kubectl get pods -A -o json | python3 <<'PY'
import json, sys
from collections import defaultdict

missing = defaultdict(list)
for pod in json.load(sys.stdin).get("items", []):
    ns = pod["metadata"]["namespace"]
    if ns in ("kube-system", "kube-public", "kube-node-lease"):
        continue
    name = pod["metadata"]["name"]
    for ctype in ("containers", "initContainers", "ephemeralContainers"):
        for c in pod["spec"].get(ctype) or []:
            res = c.get("resources") or {}
            lim = res.get("limits") or {}
            req = res.get("requests") or {}
            if not (lim.get("cpu") and lim.get("memory") and req.get("cpu") and req.get("memory")):
                missing[ns].append(f"{name}/{c['name']} ({ctype})")

print("pods with missing limits:", sum(len(v) for v in missing.values()))
for ns in sorted(missing, key=lambda x: -len(missing[x])):
    print(f"\n{ns} ({len(missing[ns])})")
    for line in sorted(set(missing[ns]))[:12]:
        print(" ", line)
PY
