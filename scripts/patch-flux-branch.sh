#!/usr/bin/env bash
set -euo pipefail
BRANCH="${1:-dev}"
ssh -o StrictHostKeyChecking=no -i "${HOME}/.ssh/homelab_vm_key" "root@${ANSIBLE_HOST:-13.140.185.246}" \
  "sudo k3s kubectl patch gitrepository homelab-repo -n flux-system --type=merge -p '{\"spec\":{\"ref\":{\"branch\":\"${BRANCH}\"}}}' && \
   sudo k3s kubectl annotate gitrepository homelab-repo -n flux-system reconcile.fluxcd.io/requestedAt=$(date -u +%Y-%m-%dT%H:%M:%SZ) --overwrite && \
   sudo k3s kubectl get gitrepository homelab-repo -n flux-system -o jsonpath='{.spec.ref.branch}{\"\\n\"}{.status.conditions[?(@.type==\"Ready\")].message}{\"\\n\"}'"
