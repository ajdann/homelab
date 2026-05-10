#!/usr/bin/env bash
# Run on k3s node (Vagrant): bash /vagrant/scripts/debugging/diag-headlamp-oidc.sh
set -euo pipefail
K="${KUBECTL:-sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml}"

echo "=== Flux GitRepository ==="
$K get gitrepository -n flux-system homelab-repo -o wide 2>&1 || true
echo
echo "=== Flux Kustomization homelab (summary) ==="
$K get kustomization -n flux-system homelab -o wide 2>&1 || true
echo
$K get kustomization -n flux-system homelab -o jsonpath='{.status.conditions[*].type}{" "}{.status.conditions[*].status}{" "}{.status.conditions[*].message}{"\n"}' 2>&1 || true
echo
echo "=== headlamp-oidc Secret (decoded non-secret fields) ==="
if $K get secret headlamp-oidc -n headlamp -o name >/dev/null 2>&1; then
  for key in OIDC_SCOPES OIDC_ISSUER_URL OIDC_CLIENT_ID OIDC_CALLBACK_URL; do
    v=$($K get secret headlamp-oidc -n headlamp -o "jsonpath={.data.$key}" 2>/dev/null | base64 -d 2>/dev/null || true)
    echo "$key=$v"
  done
else
  echo "MISSING secret headlamp-oidc in headlamp namespace"
fi
echo
echo "=== Authentik ConfigMaps (headlamp*) ==="
$K get cm -n authentik 2>/dev/null | grep -i headlamp || echo "(none matched)"
echo
if $K get cm headlamp-property-mappings -n authentik -o name >/dev/null 2>&1; then
  echo "=== headlamp-property-mappings (first 35 lines) ==="
  $K get cm headlamp-property-mappings -n authentik -o jsonpath='{.data.property-mappings\.yaml}' 2>/dev/null | head -35
else
  echo "MISSING ConfigMap authentik/headlamp-property-mappings (Flux may not have applied apps yet)"
fi
echo
echo "=== ClusterRoleBinding headlamp-oidc-view ==="
$K get clusterrolebinding headlamp-oidc-view -o yaml 2>&1 | head -45 || echo "MISSING"
echo
echo "=== K3s /etc/rancher/k3s/config.yaml (OIDC) ==="
sudo cat /etc/rancher/k3s/config.yaml 2>&1 || true
echo
echo "=== Headlamp pods ==="
$K get pods -n headlamp -o wide 2>&1 || true
echo
echo "=== Authentik server pod (for blueprint follow-up) ==="
$K get pods -n authentik -l app.kubernetes.io/name=authentik -o wide 2>&1 | head -5 || true
