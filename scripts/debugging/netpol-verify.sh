#!/usr/bin/env bash
# Post-rollout verification for the Cilium ingress network policies.
set -euo pipefail
echo "=== CiliumNetworkPolicies ==="
k3s kubectl get cnp -A

echo
echo "=== Non-Ready / non-Running pods ==="
k3s kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded 2>/dev/null || true
k3s kubectl get pods -A 2>/dev/null | awk 'NR==1 || ($2 !~ /^([0-9]+)\/\1$/)'

echo
echo "=== DROPPED flows (policy denied) in last 3000, grouped src->dst:port ==="
k3s kubectl -n kube-system exec ds/cilium -c cilium-agent -- \
  hubble observe --last 3000 --verdict DROPPED -o jsonpb 2>/dev/null \
| python3 -c '
import sys, json
from collections import Counter
c = Counter()
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    try:
        f = json.loads(line)
    except Exception:
        continue
    fl = f.get("flow", f)
    src = (fl.get("source") or {}).get("namespace") or "HOST/WORLD"
    dst = (fl.get("destination") or {}).get("namespace") or "HOST/WORLD"
    l4 = fl.get("l4") or {}
    port = ""
    for proto in ("TCP", "UDP"):
        if proto in l4:
            port = str(l4[proto].get("destination_port", ""))
    c[(src, dst, port)] += 1
if not c:
    print("  (no dropped flows)")
for (s, d, p), n in sorted(c.items(), key=lambda x: -x[1]):
    print("%6d  %-16s -> %-16s :%s" % (n, s, d, p))
'
