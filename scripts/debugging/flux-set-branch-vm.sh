#!/bin/bash
set -eu
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
BRANCH="${1:-dev}"
kubectl patch gitrepository homelab-repo -n flux-system --type merge \
  -p "{\"spec\":{\"ref\":{\"branch\":\"${BRANCH}\"}}}"
kubectl annotate gitrepository homelab-repo -n flux-system \
  "reconcile.fluxcd.io/requestedAt=$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite
kubectl get gitrepository homelab-repo -n flux-system \
  -o jsonpath='branch={.spec.ref.branch} revision={.status.artifact.revision}{"\n"}'
kubectl annotate kustomization homelab -n flux-system \
  "reconcile.fluxcd.io/requestedAt=$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite
flux reconcile kustomization homelab -n flux-system --with-source
