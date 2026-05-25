#!/usr/bin/env bash
set -euo pipefail

KEY="${HOME}/.ssh/homelab_vm_key"
HOST="azureuser@192.168.1.200"
REPO="/mnt/d/work/homelab"
SSH=(ssh -o StrictHostKeyChecking=no -i "$KEY" "$HOST")

apply_file() {
  local path="$1"
  echo "Applying $(basename "$path")"
  "${SSH[@]}" "sudo k3s kubectl apply -f -" < "$path"
}

for f in namespace.yaml helm-repository.yaml rbac.yaml helm-release.yaml; do
  apply_file "$REPO/kubernetes/infrastructure/tailscale/base/$f"
done

for i in $(seq 1 60); do
  if "${SSH[@]}" "sudo k3s kubectl get crd proxyclasses.tailscale.com" 2>/dev/null | grep -q proxyclasses; then
    echo "ProxyClass CRD ready at attempt $i"
    break
  fi
  echo "Waiting for operator CRDs... attempt $i"
  "${SSH[@]}" "sudo k3s kubectl get helmrelease,pods -n tailscale" 2>/dev/null || true
  sleep 15
done

apply_file "$REPO/kubernetes/infrastructure/tailscale/cluster/proxy-class.yaml"
apply_file "$REPO/kubernetes/infrastructure/tailscale/base/dnsconfig.yaml"

apply_file "$REPO/kubernetes/clusters/homelab/flux-system/tailscale-operator-kustomization.yaml"
apply_file "$REPO/kubernetes/clusters/homelab/flux-system/tailscale-cluster-kustomization.yaml"

"${SSH[@]}" "sudo k3s kubectl annotate kustomization homelab -n flux-system reconcile.fluxcd.io/requestedAt=$(date +%s) --overwrite"

sleep 60
"${SSH[@]}" "sudo k3s kubectl get kustomization -n flux-system"
echo "---"
"${SSH[@]}" "sudo k3s kubectl get kustomization homelab -n flux-system -o jsonpath='{.status.conditions[?(@.type==\"Ready\")].message}{\"\\n\"}'"
