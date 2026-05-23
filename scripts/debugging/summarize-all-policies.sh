#!/usr/bin/env bash
# Print PolicyReport fail counts grouped by policy name.
set -eu
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
kubectl get policyreport -A -o json | python3 -c "
import json, sys
from collections import Counter
data = json.load(sys.stdin)
by_policy = Counter()
for item in data.get('items', []):
    for r in item.get('results') or []:
        if r.get('result') == 'fail':
            by_policy[r.get('policy', '?')] += 1
total = sum(by_policy.values())
print(f'TOTAL {total}')
for pol, n in by_policy.most_common():
    print(f'{n:4d}  {pol}')
"
