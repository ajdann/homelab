#!/usr/bin/env bash
# Run on node: bash /vagrant/scripts/debugging/inspect-view-nodes.sh [clusterrole-name]
set -euo pipefail
K="${KUBECTL:-sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml}"
ROLE="${1:-view}"
$K get clusterrole "$ROLE" -o json | python3 -c "
import json, sys
doc = json.load(sys.stdin)
for i, r in enumerate(doc.get('rules') or []):
    res = r.get('resources') or []
    if 'nodes' in res:
        print(i, repr(r.get('apiGroups')), res, r.get('verbs'))
"
