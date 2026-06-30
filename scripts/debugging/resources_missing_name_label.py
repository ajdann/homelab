#!/usr/bin/env python3
"""Read kubectl get <kind> -A -o json from stdin; list objects missing app.kubernetes.io/name."""
import json
import sys
from collections import defaultdict

raw = sys.stdin.buffer.read()
start = raw.find(b"{")
data = json.loads(raw[start:])

skip_ns = {"kube-system", "kube-public", "kube-node-lease"}
missing = defaultdict(list)

for item in data.get("items", []):
    ns = item["metadata"].get("namespace", "")
    if ns in skip_ns:
        continue
    labels = (item.get("metadata") or {}).get("labels") or {}
    if labels.get("app.kubernetes.io/name"):
        continue
    kind = item.get("kind", "?")
    name = item["metadata"]["name"]
    missing[ns].append(f"{kind}/{name}")

print("missing app.kubernetes.io/name:", sum(len(v) for v in missing.values()))
for ns in sorted(missing, key=lambda x: -len(missing[x])):
    print(f"\n{ns} ({len(missing[ns])})")
    for line in sorted(missing[ns])[:25]:
        print(" ", line)
