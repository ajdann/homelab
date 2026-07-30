#!/usr/bin/env bash
# Query the Otterize network-mapper (OSS) for a cluster-wide traffic map and policy export.
# Requires the `otterize` CLI locally + a working kubeconfig (KUBECONFIG or secrets/kubeconfig-tailscale).
#
# Install the CLI (once):
#   Linux/macOS: brew install otterize-cli   OR   see https://docs.otterize.com/cli
#
# Usage:
#   KUBECONFIG=secrets/kubeconfig-tailscale scripts/debugging/otterize-map.sh list
#   KUBECONFIG=secrets/kubeconfig-tailscale scripts/debugging/otterize-map.sh visualize map.png
#   KUBECONFIG=secrets/kubeconfig-tailscale scripts/debugging/otterize-map.sh export-cilium
set -euo pipefail
cmd="${1:-list}"
case "$cmd" in
  list)
    otterize network-mapper list
    ;;
  visualize)
    out="${2:-otterize-map.png}"
    # Renders a service-map graph image (cluster-wide, cross-namespace).
    otterize network-mapper visualize -o "$out"
    echo "Wrote $out"
    ;;
  export-cilium)
    # Generate CiliumNetworkPolicies from observed traffic (review before applying!).
    otterize network-mapper export --server-output-type=cilium
    ;;
  export-intents)
    otterize network-mapper export
    ;;
  *)
    echo "usage: $0 [list|visualize <file.png>|export-cilium|export-intents]" >&2
    exit 1
    ;;
esac
