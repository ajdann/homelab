#!/usr/bin/env bash
set -euo pipefail
umask 077
cd /root
manager_ip=${1:?missing manager IP}
agent_ip=${2:?missing agent IP}
version=5.0.0
installer=/root/wazuh-install-${version}.sh
log=/root/wazuh-install.log
expected=9f65bb1e62df533bfcefae31de4208a1457b2e8cd095822b13c4fcbfc0a91073

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y curl ca-certificates ufw

# VirtualBox NAT port forwarding reaches the guest from 10.0.2.2.
ufw default deny incoming
ufw default allow outgoing
ufw allow from 10.0.2.2 to any port 22 proto tcp
ufw allow from 10.0.2.2 to any port 443 proto tcp
ufw allow from "$agent_ip" to any port 1517 proto tcp
ufw --force enable

if [[ -f /root/.homelab-wazuh-install-complete ]]; then
  exit 0
fi
for package in wazuh-manager wazuh-indexer wazuh-dashboard; do
  if [[ $(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null || true) == installed ]]; then
    echo "Existing Wazuh packages found without the completion marker. Inspect the installation before retrying." >&2
    exit 1
  fi
done
curl --fail --silent --show-error --location --retry 3 \
  "https://packages.wazuh.com/production/5.x/installation-assistant/wazuh-install-${version}.sh" -o "$installer"
printf '%s  %s\n' "$expected" "$installer" | sha256sum --check --status
chmod 0700 "$installer"
# The assistant prints generated credentials, so keep output in a root-only file.
if ! bash "$installer" --all-in-one --install-dependencies --agent-san "$manager_ip" >"$log" 2>&1; then
  echo "Wazuh installation failed. Inspect /root/wazuh-install.log inside the VM." >&2
  exit 1
fi
for service in wazuh-manager wazuh-indexer wazuh-dashboard; do
  systemctl is-active --quiet "$service"
done
touch /root/.homelab-wazuh-install-complete
echo "Wazuh installation complete. The dashboard credentials are in /root/wazuh-install.log."
