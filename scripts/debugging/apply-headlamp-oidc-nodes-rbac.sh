#!/usr/bin/env bash
# Run on k3s node: bash /vagrant/scripts/debugging/apply-headlamp-oidc-nodes-rbac.sh
set -euo pipefail
K="${KUBECTL:-sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml}"
$K delete clusterrole headlamp-oidc-read --ignore-not-found
BR="$($K get clusterrolebinding headlamp-oidc-view -o jsonpath='{.roleRef.name}' 2>/dev/null || true)"
echo "headlamp-oidc-view roleRef=${BR:-<missing>}"
if [[ -n "${BR}" && "${BR}" != "view" ]]; then
  echo "Deleting headlamp-oidc-view (must recreate with roleRef view)..."
  $K delete clusterrolebinding headlamp-oidc-view --ignore-not-found
fi
$K apply -f /vagrant/scripts/debugging/headlamp-oidc-nodes-rbac.yaml
echo "Done."
