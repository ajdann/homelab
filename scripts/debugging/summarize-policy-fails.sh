#!/usr/bin/env bash
# Summarize Kyverno PolicyReport failures by policy name.
# Usage: KUBECONFIG=... bash scripts/debugging/summarize-policy-fails.sh [policy-name]
set -eu
POLICY="${1:-}"
kubectl get policyreport -A -o json | python3 -c "
import json, sys
from collections import Counter
policy_filter = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else None
data = json.load(sys.stdin)
by_ns = Counter()
details = []
for item in data.get('items', []):
    ns = item['metadata'].get('namespace', '')
    report = item['metadata'].get('name', '')
    for r in item.get('results') or []:
        if r.get('result') != 'fail':
            continue
        pol = r.get('policy', '')
        if policy_filter and pol != policy_filter:
            continue
        by_ns[ns] += 1
        details.append((ns, report, pol, r.get('kind', ''), r.get('name', ''), r.get('message', '')[:70]))
print('TOTAL', len(details))
for ns, n in by_ns.most_common(20):
    print(f'{n:3d}  {ns}')
if policy_filter:
    print('--- details ---')
    for row in details[:40]:
        print(' | '.join(row))
" "$POLICY"
