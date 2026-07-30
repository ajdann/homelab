#!/usr/bin/env bash
# Summarize cross-namespace Cilium flows (src ns -> dst ns :port) from Hubble.
# Run on the k3s node (uses the cilium agent's hubble socket).
set -euo pipefail
LAST="${1:-4000}"
k3s kubectl -n kube-system exec ds/cilium -c cilium-agent -- \
  hubble observe --last "$LAST" --verdict FORWARDED -o jsonpb 2>/dev/null \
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
    if src == dst:
        continue
    c[(src, dst, port)] += 1
for (s, d, p), n in sorted(c.items(), key=lambda x: (-x[1])):
    print("%6d  %-16s -> %-16s :%s" % (n, s, d, p))
'
