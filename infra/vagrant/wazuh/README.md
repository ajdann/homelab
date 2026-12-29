# Wazuh VM

[Why Wazuh runs outside K3s](../../../docs/decisions/0001-wazuh-vm.md)

The Wazuh 5.0 all-in-one VM is disabled in `vagrant/config/vm_resources.rb`.
It uses 4 vCPU, 8 GB RAM, a 120 GB disk and the private K3s VirtualBox network.
The vagrant-disksize plugin is required. Dashboard port 8443 and SSH port 22023
bind to the host loopback. The manager accepts agent HTTPS on port 1517 from
the first K3s master address.

Enable the VM in the resource settings when ready. The provisioner uses the
official checksum-pinned Wazuh installation assistant and keeps its generated
credentials in root-only `/root/wazuh-install.log` on the Wazuh VM. Open
`https://127.0.0.1:8443` on the host. Wazuh uses its own CA, so the browser
needs to trust the Wazuh dashboard certificate. The Wazuh VM has no shared
repository folder.

Agent enrollment is a separate provisioning step. Create a short-lived, single-use
token on the manager for its private IP, transfer it through a trusted channel to
`/root/wazuh-enrollment-token` on the K3s host with owner root and mode 0600, then
run `infra/ansible/playbooks/wazuh5-agent.yaml` against the K3s inventory. The
playbook installs the pinned 5.0 agent, enrolls it with the token, removes the token
after successful enrollment and configures Suricata EVE input. Wazuh's default
agent configuration supplies inventory, file integrity monitoring and assessment.
If enrollment was interrupted and an agent key already exists without the playbook
marker, the playbook stops for manual recovery instead of reusing the token.
The retired 4.x agent playbook uses a different enrollment protocol.

The first runtime session must confirm private networking, firewall rules, service
health, available disk and memory, token enrollment and Suricata event delivery.
If provisioning fails, inspect the root-only log. The installer refuses to overwrite
an existing partial installation.

## Investigate Suricata events in Wazuh

After enrollment, enable the built-in Suricata integration in **Ruleset
management**. In **Threat intelligence → Threat Hunting → Findings**, filter for
`wazuh.integration.name: suricata` and open a finding to inspect the agent,
matched rule and observed addresses. Check **Discover** for ingested events if
the filter returns no findings. The playbook reads the host IDS EVE file.
The separate Tailscale relay IPS file needs its own integration before its
blocked traffic can be investigated here.

Use the same Wazuh dashboard for Ubuntu Configuration Assessment and File
Integrity Monitoring. See the [Wazuh Suricata integration guide](https://documentation.wazuh.com/current/proof-of-concept-guide/network-ids-integration.html).
