#!/usr/bin/env bash
# Usage: summarize-namespace-fails.sh [namespace]
set -eu
NS="${1:-authentik}"
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
kubectl get policyreport -n "$NS" -o json | python3 -c "
import json, sys
from collections import Counter
ns = sys.argv[1]
data = json.load(sys.stdin)
by_policy = Counter()
reports = len(data.get('items', []))
for item in data.get('items', []):
    for r in item.get('results') or []:
        if r.get('result') == 'fail':
            by_policy[r.get('policy', '?')] += 1
total = sum(by_policy.values())
print(f'namespace: {ns}')
print(f'PolicyReport objects: {reports}')
print(f'Total fail results (what UI often sums): {total}')
print('Fails by policy:')
for p, n in by_policy.most_common():
    print(f'  {n:3d}  {p}')
" "$NS"
