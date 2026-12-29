# Security stack

Defense in depth: network access, policy, runtime detection, compliance scanning, and observability.

## Cluster controls and optional services

Gate: `kubernetes/infrastructure/overlays/dev/kustomization.yaml` and `kubernetes/apps/overlays/dev/kustomization.yaml`.


| Tool                | Role                                                   |
| ------------------- | ------------------------------------------------------ |
| **Tailscale**       | Zero-trust access; no public Kubernetes API            |
| **Kyverno**         | Policy engine (audit mode in dev)                      |
| **Policy Reporter** | Policy violation UI                                    |
| **Falco**           | Runtime syscall / K8s audit anomalies                  |
| **Falcosidekick**   | Falco events → Loki                                    |
| **Kubescape**       | **Disabled** — overlapped Trivy (config/compliance); use its CLI on-demand for MITRE ATT&CK |
| **Trivy Operator**  | Config-audit, RBAC & infra assessment + CIS/NSA/PSS compliance (image CVE scan off — see note) |
| **Wazuh**           | SIEM / FIM — [optional VM](decisions/0001-wazuh-vm.md), disabled by default  |
| **Nessus**          | Optional external Vagrant VM, not in cluster manifests |


### Image vulnerability scanning: intentionally off

Trivy's image CVE scanner (`vulnerabilityScannerEnabled: false`) and Kubescape's image-vuln path
are **disabled on purpose**. This homelab builds no images, so image CVEs are mostly un-actionable
(the only fix is bumping the upstream chart) and the per-image scan jobs are the heaviest workload.
We keep only the scanners whose findings are actionable on our own manifests/cluster — **config
audit, RBAC, infra assessment, CIS compliance** (Trivy) and **NSA/MITRE/CIS posture** (Kubescape).

Image freshness (the real remediation for third-party CVEs) is handled by **Renovate**, which opens
chart/image-bump PRs against `dev` — see [renovate.json5](../renovate.json5). To restore image CVE
visibility, set `vulnerabilityScannerEnabled: true` in the Trivy HelmRelease (the colocated
`.trivyignore` + `ignorePolicy` there stay dormant until then).

pfSense export: `infra/pfsense/pfsense-config.xml`

## Edge / ingress exposure

All app ingress funnels through a **single entry point**: the node's kernel-mode `tailscale serve` on `:443`
(tailnet-only) does TCP passthrough to the **Envoy Gateway** HTTPS NodePort, which terminates TLS with the
local `home.lab` CA and routes by hostname (`*.home.lab`). Apps are reachable only over the tailnet (plus a
hosts-file entry); no per-service Tailscale ingresses remain — the operator serves **only** the kube-API proxy.

- **Firewall requirement (important):** the Envoy Gateway proxy Service is type `LoadBalancer`, so k3s
ServiceLB binds host `:443` (and the `30000–32767` NodePort range) on **all** interfaces, including the
public VPS IP. This **must be blocked** from the public internet so the only ingress path is the tailnet.
This is now enforced on the node by the **nftables backstop** (see [Host firewall](#host-firewall-layered)
below) — no external pfSense needed. Verify: `kubectl -n envoy-gateway-system get svc` (LoadBalancer),
and from outside the tailnet confirm `:443` is not reachable.
- **Single point of failure:** one node's Tailscale + one Envoy proxy front everything (no HA). Acceptable for
a single-node homelab; if that node/Tailscale restarts, all app ingress blips until it recovers.
- **apiserver OIDC linchpin:** the kube-apiserver reaches `dex.home.lab` via `/etc/hosts` → `127.0.0.1:443`
(ServiceLB). If the Gateway Service is switched away from `LoadBalancer`, both the browser path and
Headlamp's cluster login break.

Grafana security dashboards (Falco, Kubescape, Trivy): **Security** folder — [../kubernetes/infrastructure/loki-stack/base/README.md](../kubernetes/infrastructure/loki-stack/base/README.md).

## Host firewall (layered)

Three complementary, all-FOSS layers protect the node's public interface. Enforcement is owned by
Cilium; nftables is an always-on backstop; CrowdSec adds detection and auto-bans.

| Layer | What | Where |
| ----- | ---- | ----- |
| **nftables backstop** | OS-level default-deny on the **public NIC only** (SSH `22` + Tailscale UDP `41641` + ICMP + established allowed; `:443`/`:80`, NodePorts `30000–32767`, kubelet `10250`, kube-API `6443` dropped). Boot-independent of k3s/Cilium, so exposure stays closed even if the CNI is down. | Ansible role `infra/ansible/roles/host_firewall/` (runs in `k8s-server.yaml` after `node_bootstrap`) |
| **Cilium Host Firewall** | eBPF, identity-aware host enforcement via `CiliumClusterwideNetworkPolicy` on the host endpoint; flows visible in Hubble. Introduced in audit mode first. | `hostFirewall.enabled` in `kubernetes/infrastructure/cilium/base/helm-release.yaml` (+ bootstrap template) and `kubernetes/infrastructure/network-policies/base/host-firewall-ccnp.yaml` |
| **CrowdSec** | Behavioural detection from host logs + community threat intel; bans via `cs-firewall-bouncer` (its own nftables table, no collision with the backstop). Metrics + Grafana dashboard. | Ansible role `infra/ansible/roles/crowdsec/` |

Design notes:

- **No `flush ruleset`** anywhere — the backstop replaces only its own `homelab_backstop` table, so the
  Cilium and CrowdSec nftables tables are left intact.
- **Interface auto-detected** from `ansible_default_ipv4.interface` (never hardcoded); override with
  `host_firewall_public_iface`. Toggles: `host_firewall_enable`, `host_firewall_allow_tcp/udp` in
  `infra/ansible/group_vars/all.yaml`.
- **SSH stays public** for now so Ansible can manage the node over the public IP. Recovery path if a rule
  locks you out: Contabo VNC console. Dynamic tailnet-only SSH close is a future step.

Roadmap and open hardening items (audit→enforce runbook, detection layer, going-public checklist):
[research/security-hardening.md](research/security-hardening.md).

## Ubuntu host audit

The Ubuntu host audit role schedules Lynis daily, first about 15 minutes after boot.
Alloy sends only the audit summary or a failure status to Loki. On failure, read
the diagnostic output on the host with `sudo journalctl -u homelab-lynis.service -n 100`.
The root-only `/var/log/homelab-lynis/report.dat` holds the last successful report.
The index depends on the Lynis version and profile. It is not a CIS compliance percentage.

An unprivileged hourly timer reads public GitHub Actions metadata for the latest
dev push. The run ID, revision, job outcomes and unexpired image bundle names
distinguish skipped checks from successful scans. Bundles belong to the run and
can include earlier attempts. Verify their digest and advisory findings in Actions.
No token or artifact download is needed. Rate limits and API failures produce an
unavailable event. The request discloses the node's egress IP to GitHub.

During the final exercise compare `journalctl -u homelab-lynis -u homelab-delivery`
with `{job="security-evidence"}` in Loki. Expect one daily audit and hourly workflow
snapshots per master. Disable both homelab timers with `systemctl disable --now
homelab-lynis.timer homelab-delivery.timer` and revert the role and Alloy changes
to stop collection. A Git revert alone cannot remove installed units.

auditd records changes to SSH, sudo and local account files. Use `sudo ausearch -k homelab_ssh_config -i`
to inspect SSH configuration events. Track findings and retest in [#62](https://github.com/ajdann/homelab/issues/62).

### Optional SSH hardening

Use [ssh-hardening.yaml](../infra/ansible/playbooks/ssh-hardening.yaml) on one Ubuntu
K3s host at a time. Before applying, open a fresh key-based SSH session as the
non-root Ansible user, confirm sudo works, and confirm console access. Check
existing OpenSSH `Match` rules for root and every administrative access path.
Connection-specific settings can change the result from the global defaults.

For the local VM, verify the port with `vagrant ssh-config k3s-master-1` from
`infra/`. Run from the repo root and replace `22022` if the reported port differs.

```bash
ansible-playbook -i infra/ansible/inventory/vagrant.yaml \
  infra/ansible/playbooks/ssh-hardening.yaml --limit k3s-master-1 \
  -e ansible_port=22022 -e ssh_hardening_state=present
```

The managed global settings require public-key authentication and disable direct
root login, password authentication and keyboard-interactive authentication. Normal Vagrant
provisioning does not invoke it. Ansible checks the complete candidate with
`sshd -t -f`, then validates the installed configuration with `sshd -t` before
reloading SSH. Check mode previews the edit. Live validation runs when applying.

Keep the original session open. From a new session check key-based login and
sudo. Use `sudo sshd -T -C user=USER,host=CLIENT,addr=CLIENT_IP` on the host to
check the effective settings for root and the administrator from their actual
client locations. Roll back by repeating the
command with `ssh_hardening_state=absent`. If SSH is inaccessible, use the console
to remove the marked block, then run `sudo sshd -t` before
`sudo systemctl reload ssh.service`. Runtime verification is tracked in
[#100](https://github.com/ajdann/homelab/issues/100).

## Legacy Wazuh credentials

Treat the retired Kubernetes deployment's keys and passwords as exposed. Before reusing any related installation or publishing the repository, confirm whether the old CA, service credentials or agent enrollment material are still trusted. Rotate or revoke any active material and generate fresh credentials outside Git for the new profile. Track private verification under [#92](https://github.com/ajdann/homelab/issues/92) and the publication gate under [#71](https://github.com/ajdann/homelab/issues/71).

## Local capacity and storage

Check [VM allocations](../infra/vagrant/config/vm_resources.rb) before enabling
another guest. The [Wazuh VM](../infra/vagrant/wazuh/README.md) has its own disk.
Grafana and Loki use [K3s persistent volumes](../kubernetes/infrastructure/loki-stack/base/storage.yaml).
Volume requests alone do not establish how many days of logs will fit.

## High availability (optional)

Multi-master + HAProxy/Keepalived scaffold: `infra/ansible/inventory/hosts.yaml`. Default path is **single-node** (`single-node.yaml`).