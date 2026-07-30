#!/usr/bin/env bash
# Install secrets/vm_ssh_pub_key on a fresh remote VPS (Contabo, etc.) for Ansible.
# Fresh Contabo images often only have password auth until you copy your homelab key.
#
# Usage (WSL):
#   INVENTORY=contabo bash scripts/bootstrap-remote-ssh-key.sh
#   # or with password from env (not stored in shell history if you use read -s):
#   read -s -p "root password: " CONTABO_ROOT_PASSWORD; echo
#   CONTABO_ROOT_PASSWORD="$CONTABO_ROOT_PASSWORD" INVENTORY=contabo bash scripts/bootstrap-remote-ssh-key.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INVENTORY="${HOMELAB_INVENTORY_FILE:-$REPO_ROOT/infra/ansible/inventory/${INVENTORY:-contabo}.yaml}"
PUB_KEY="${REPO_ROOT}/secrets/vm_ssh_pub_key"
PRIV_KEY="${HOMELAB_SSH_KEY:-$REPO_ROOT/secrets/vm_ssh_private_key}"

ansible_host=$(grep -E '^\s+ansible_host:' "$INVENTORY" | head -1 | tr -d '\r' | awk '{print $2}')
ansible_user=$(grep -E '^\s+ansible_user:' "$INVENTORY" | head -1 | tr -d '\r' | awk '{print $2}')

if [[ ! -f "$INVENTORY" || -z "$ansible_host" || -z "$ansible_user" ]]; then
  echo "error: parse ansible_host/user from $INVENTORY" >&2
  exit 1
fi
if [[ ! -f "$PUB_KEY" ]]; then
  echo "error: missing $PUB_KEY" >&2
  exit 1
fi

usable_key="$(mktemp)"
chmod 600 "$usable_key"
cp "$PRIV_KEY" "$usable_key"
trap 'rm -f "$usable_key"' EXIT

echo "Target: ${ansible_user}@${ansible_host}"
echo "Checking TCP/22..."
if ! nc -z -w 5 "$ansible_host" 22 2>/dev/null; then
  echo "error: ${ansible_host}:22 unreachable (VM stopped, firewall, or wrong IP?)" >&2
  echo "  - Contabo panel: ensure VPS is Running" >&2
  echo "  - Confirm IP still matches infra/ansible/inventory/contabo.yaml" >&2
  exit 1
fi

ssh-keygen -R "$ansible_host" -f "$HOME/.ssh/known_hosts" 2>/dev/null || true

if ssh -o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new \
  -i "$usable_key" "${ansible_user}@${ansible_host}" true 2>/dev/null; then
  echo "SSH key auth already works."
  exit 0
fi

password="${CONTABO_ROOT_PASSWORD:-${REMOTE_ROOT_PASSWORD:-}}"
if [[ -z "$password" && -f "${REPO_ROOT}/secrets/vm_password" ]]; then
  password="$(tr -d '\r\n' < "${REPO_ROOT}/secrets/vm_password")"
fi
if [[ -z "$password" ]]; then
  echo "Key auth failed; need root password for ssh-copy-id."
  read -r -s -p "Password for ${ansible_user}@${ansible_host}: " password
  echo
fi

if ! command -v sshpass >/dev/null 2>&1; then
  echo "Installing sshpass..."
  sudo apt-get update -qq && sudo apt-get install -y -qq sshpass
fi

SSHPASS="$password" sshpass -e ssh-copy-id -o StrictHostKeyChecking=accept-new \
  -i "$usable_key" "${ansible_user}@${ansible_host}"

echo "OK: key installed. Test: ssh -i $usable_key ${ansible_user}@${ansible_host} hostname"
