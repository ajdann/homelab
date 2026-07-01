#!/usr/bin/env bash
# Verify require-network-policy is Audit/non-blocking and its background reports work.
set -euo pipefail
echo "=== Admission test: create namespace without a netpol (Audit must ALLOW) ==="
k3s kubectl create ns netpol-audit-test --dry-run=server -o name || echo "BLOCKED (unexpected)"

echo
echo "=== require-network-policy results (background PolicyReports) ==="
k3s kubectl get policyreport,clusterpolicyreport -A -o json 2>/dev/null | python3 -c '
import sys, json
d = json.load(sys.stdin)
rows = []
for it in d.get("items", []):
    for r in it.get("results", []):
        if r.get("policy") == "require-network-policy":
            res = (r.get("resources") or [{}])[0]
            rows.append((r.get("result"), res.get("name", "?")))
if not rows:
    print("  (no results yet - background scan may still be running)")
from collections import Counter
c = Counter(x[0] for x in rows)
print("  summary:", dict(c))
for result, name in sorted(rows):
    print("  %-6s %s" % (result, name))
'
