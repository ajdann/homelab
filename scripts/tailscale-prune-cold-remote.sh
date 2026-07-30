#!/usr/bin/env bash
# Run tailscale-prune-devices.sh only when the remote node has no K3s yet (cold start).
# Used by `make remote-cluster` / `make proxmox-cluster` so re-runs do not delete live ingress proxies.
#
# Usage:
#   scripts/tailscale-prune-cold-remote.sh [--all-with-tag tag:k8s-operator ...] --execute --yes
#   scripts/tailscale-prune-cold-remote.sh --k8s-operator-duplicates --execute --yes
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INVENTORY="${HOMELAB_INVENTORY_FILE:-$REPO_ROOT/infra/ansible/inventory/${HOMELAB_INVENTORY:-home-lan}.yaml}"
SSH_KEY="${HOMELAB_SSH_KEY:-$REPO_ROOT/secrets/vm_ssh_private_key}"
PRUNE_SCRIPT="$REPO_ROOT/scripts/tailscale-prune-devices.sh"

if [[ ! -f "$INVENTORY" ]]; then
  echo "error: inventory not found: $INVENTORY" >&2
  exit 1
fi

if [[ ! -f "$PRUNE_SCRIPT" ]]; then
  echo "error: $PRUNE_SCRIPT not found" >&2
  exit 1
fi

ansible_host=$(grep -E '^\s+ansible_host:' "$INVENTORY" | head -1 | tr -d '\r' | awk '{print $2}')
ansible_user=$(grep -E '^\s+ansible_user:' "$INVENTORY" | head -1 | tr -d '\r' | awk '{print $2}')

if [[ -z "$ansible_host" || -z "$ansible_user" ]]; then
  echo "error: could not parse ansible_host/ansible_user from $INVENTORY" >&2
  exit 1
fi

if [[ ! -f "$SSH_KEY" ]]; then
  echo "error: SSH key not found: $SSH_KEY" >&2
  exit 1
fi

# OpenSSH rejects world-readable keys (common on /mnt/c DrvFs). Use a private temp copy.
usable_key="$(mktemp)"
cp -f "$SSH_KEY" "$usable_key"
chmod 600 "$usable_key"
trap 'rm -f "$usable_key"' EXIT

ssh_opts=(-o BatchMode=yes -o StrictHostKeyChecking=no -o ConnectTimeout=15 -i "$usable_key")

set +e
ssh "${ssh_opts[@]}" "${ansible_user}@${ansible_host}" 'test -f /etc/rancher/k3s/k3s.yaml'
k3s_present_rc=$?
ssh "${ssh_opts[@]}" "${ansible_user}@${ansible_host}" 'true'
ssh_rc=$?
set -e

if [[ "$ssh_rc" -ne 0 ]]; then
  echo "error: cannot SSH to ${ansible_user}@${ansible_host} (key: ${usable_key})" >&2
  exit 1
fi

if [[ "$k3s_present_rc" -eq 0 ]]; then
  echo "Tailscale tailnet prune skipped (K3s already installed on ${ansible_host})."
  exit 0
fi

echo "Cold start on ${ansible_user}@${ansible_host} — pruning stale Tailscale k8s devices..."
if [[ $# -gt 0 ]]; then
  exec bash "$PRUNE_SCRIPT" "$@"
fi

# Default: same tags as make vagrant-cluster / Ansible k3s_server role.
exec bash "$PRUNE_SCRIPT" \
  --all-with-tag tag:k8s-operator \
  --all-with-tag tag:k8s \
  --execute --yes
