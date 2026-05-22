#!/usr/bin/env bash
# Write secrets/kubeconfig-tailscale for kubectl/MCP via Tailscale API server proxy.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${REPO_ROOT}/secrets/kubeconfig-tailscale"
PROXY="${TAILSCALE_K8S_PROXY:-tailscale-operator}"

mkdir -p "${REPO_ROOT}/secrets"
: >"${DEST}"
export KUBECONFIG="${DEST}"

echo "Writing Tailscale kubeconfig to ${DEST} (proxy: ${PROXY}) ..."
tailscale configure kubeconfig "${PROXY}"

echo "Verify: kubectl --kubeconfig ${DEST} get nodes"
kubectl --kubeconfig "${DEST}" get nodes

echo "Done. MCP kubernetes/flux use secrets/kubeconfig-tailscale"
