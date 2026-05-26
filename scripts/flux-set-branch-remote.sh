#!/usr/bin/env bash
set -euo pipefail
KEY="${HOME}/.ssh/homelab_vm_key"
HOST="azureuser@192.168.1.200"
BRANCH="feature/pocket-id-migration"
SSH=(ssh -o StrictHostKeyChecking=no -i "$KEY" "$HOST")

"${SSH[@]}" "sudo k3s kubectl patch gitrepository homelab-repo -n flux-system --type merge -p '{\"spec\":{\"ref\":{\"branch\":\"${BRANCH}\"}}}'"
"${SSH[@]}" "sudo k3s kubectl annotate gitrepository homelab-repo -n flux-system reconcile.fluxcd.io/requestedAt=$(date -u +%Y-%m-%dT%H:%M:%SZ) --overwrite"
"${SSH[@]}" "sudo k3s kubectl get gitrepository homelab-repo -n flux-system"
