#!/usr/bin/env bash
# Remove scale-to-zero ReplicaSets so Kyverno PolicyReports stop auditing stale pod templates.
set -euo pipefail
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
NAMESPACES="${*:-monitoring prometheus kyverno authentik reloader policy-reporter homepage headlamp}"

for ns in $NAMESPACES; do
  echo "=== $ns ==="
  kubectl get rs -n "$ns" -o json | python3 -c "
import json, sys, subprocess
ns = sys.argv[1]
for rs in json.load(sys.stdin).get('items', []):
    if (rs.get('spec') or {}).get('replicas', 0) != 0:
        continue
    name = rs['metadata']['name']
    print(f'delete {name}')
    subprocess.run(['kubectl', 'delete', 'rs', '-n', ns, name], check=False)
" "$ns"
done
echo "Done."
