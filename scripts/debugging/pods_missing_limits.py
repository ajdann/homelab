#!/usr/bin/env python3
"""Read pods JSON from stdin; list containers missing CPU/memory requests+limits."""
import json
import sys
from collections import defaultdict

raw = sys.stdin.buffer.read()
start = raw.find(b"{")
data = json.loads(raw[start:])

missing = defaultdict(list)
for pod in data.get("items", []):
    ns = pod["metadata"]["namespace"]
    if ns in ("kube-system", "kube-public", "kube-node-lease"):
        continue
    name = pod["metadata"]["name"]
    for ctype in ("containers", "initContainers", "ephemeralContainers"):
        for c in pod["spec"].get(ctype) or []:
            res = c.get("resources") or {}
            lim = res.get("limits") or {}
            req = res.get("requests") or {}
            ok = all([lim.get("cpu"), lim.get("memory"), req.get("cpu"), req.get("memory")])
            if not ok:
                missing[ns].append(f"{name}/{c['name']} ({ctype})")

print("containers missing full limits:", sum(len(v) for v in missing.values()))
for ns in sorted(missing, key=lambda x: -len(missing[x])):
    print(f"\n{ns} ({len(missing[ns])})")
    for line in sorted(set(missing[ns]))[:20]:
        print(" ", line)
