#!/usr/bin/env bash
# Point Flux GitRepository at a branch and trigger reconcile (live cluster switch).
# Step 2 of git-workflow: required after editing gitrepository.yaml — see .cursor/rules/git-workflow.mdc
set -euo pipefail
BRANCH="${1:?usage: flux-set-branch.sh <branch>}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KUBECONFIG="${KUBECONFIG:-${REPO_ROOT}/secrets/kubeconfig-tailscale}"
export KUBECONFIG

kubectl patch gitrepository homelab-repo -n flux-system --type merge \
  -p "{\"spec\":{\"ref\":{\"branch\":\"${BRANCH}\"}}}"
kubectl annotate gitrepository homelab-repo -n flux-system \
  "reconcile.fluxcd.io/requestedAt=$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite

echo "Flux GitRepository homelab-repo -> branch: ${BRANCH}"
kubectl get gitrepository homelab-repo -n flux-system
