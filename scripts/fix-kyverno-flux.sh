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

for f in namespace.yaml helm-repository.yaml helm-release.yaml; do
  apply_file "$REPO/kubernetes/infrastructure/kyverno/base/$f"
done

for i in $(seq 1 40); do
  if "${SSH[@]}" "sudo k3s kubectl get crd clusterpolicies.kyverno.io" 2>/dev/null | grep -q clusterpolicies; then
    echo "Kyverno ClusterPolicy CRD ready at attempt $i"
    break
  fi
  echo "Waiting for Kyverno CRDs... attempt $i"
  sleep 15
done

for f in kyverno-operator-kustomization.yaml kyverno-policies-kustomization.yaml; do
  if [[ -f "$REPO/kubernetes/clusters/homelab/flux-system/$f" ]]; then
    echo "Skip Flux CR $f until Git branch has operator/policies paths"
  fi
done

"${SSH[@]}" "sudo k3s kubectl annotate kustomization homelab -n flux-system reconcile.fluxcd.io/requestedAt=$(date +%s) --overwrite"

sleep 90
"${SSH[@]}" "sudo k3s kubectl get kustomization -n flux-system"
echo "---"
"${SSH[@]}" "sudo k3s kubectl get kustomization homelab -n flux-system -o jsonpath='{.status.conditions[?(@.type=\"Ready\")].message}{\"\\n\"}'"
echo "--- pods ---"
"${SSH[@]}" "sudo k3s kubectl get pods -A --no-headers" | head -40
