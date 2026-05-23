#!/usr/bin/env bash
# Trigger Kyverno rescan and print fail counts per policy.
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"

echo "=== Trigger background scan ==="
for p in $(kubectl get clusterpolicy -o jsonpath='{.items[*].metadata.name}'); do
  kubectl annotate clusterpolicy "$p" policies.kyverno.io/trigger="$(date -Iseconds)" --overwrite >/dev/null
done
kubectl rollout restart deployment -n kyverno -l app.kubernetes.io/component=reports-controller 2>/dev/null || true
kubectl rollout status deployment -n kyverno -l app.kubernetes.io/component=reports-controller --timeout=180s 2>/dev/null || true

echo "=== Wait for reports (90s) ==="
sleep 90

echo "=== PolicyReport fail counts ==="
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
print('TOTAL fails:', total)
for pol, n in by_policy.most_common(20):
    print(f'  {n:4d}  {pol}')
"

echo "=== Live pods missing limits (excluding kube-system) ==="
kubectl get pods -A -o json | python3 /vagrant/scripts/debugging/pods_missing_limits.py
