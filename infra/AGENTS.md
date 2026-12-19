# INFRA — IaC & VM Provisioning

## OVERVIEW

Three provisioning paths: Ansible (primary), Terraform (Proxmox VMs), Vagrant (local dev). Ansible is the only actively used bootstrap path.

## STRUCTURE

```
infra/
├── ansible/
│   ├── playbooks/        # 9 playbooks — entry points for all operations
│   ├── roles/            # 10 roles (see role map below)
│   ├── inventory/        # Remote: home-lan, contabo, … (INVENTORY=); vagrant; hosts (multi-node)
│   ├── group_vars/       # all.yaml (global + K3s apiserver OIDC toggles), proxmox.yaml
│   ├── ansible.cfg       # Default inventory: hosts.yaml, roles_path: ./roles
│   ├── requirements.yaml # Galaxy collections: community.general, community.proxmox, kubernetes.core
│   └── requirements.txt  # Python deps for pip install inside VMs
├── terraform/            # Proxmox VM provisioning (alternative to Vagrant)
├── vagrant/
│   ├── config/vm_resources.rb  # VM specs: CPU, memory, IPs, enabled/disabled
│   ├── lib/helpers.rb          # Netplan template + VirtualBox DHCP hack
│   ├── powershell.ps1          # WSL→Windows sync helper script
│   └── vms/              # 5 VM definitions (Ruby): pfsense, nessus, haproxy, k3s_master, k3s_workers
├── flatcar/              # Alternative: Flatcar Linux + kubeadm (not K3s)
│   └── butane.yaml
├── pfsense/              # pfSense firewall export
│   └── pfsense-config.xml
└── Vagrantfile           # Loads vagrant/config + vagrant/vms/*.rb, mounts parent as /vagrant
```

## WHERE TO LOOK

| Task | Location | Notes |
|------|----------|-------|
| Add playbook | `ansible/playbooks/` | Target a host group, include roles, reference `group_vars/all.yaml` |
| Add role | `ansible/roles/<name>/` | tasks/main.yaml required. Optional: defaults/, vars/, handlers/, templates/ |
| Change VM resources | `vagrant/config/vm_resources.rb` | Toggle `enabled: true/false`, set CPU/memory/IPs |
| Add Vagrant VM | `vagrant/vms/<name>.rb` | Define `configure_<name>(config)`, add call in `Vagrantfile` |
| Change inventory | `ansible/inventory/` | `INVENTORY=contabo\|home-lan` for remote; `vagrant.yaml` for local |
| Headlamp / K3s apiserver OIDC toggles | `ansible/group_vars/all.yaml` | `k3s_apiserver_oidc_enable`, `headlamp_oidc_k8s_group`, `headlamp_oidc_k8s_user_emails`, … |
| Proxmox VMs | `terraform/main.tf` + `terraform.tfvars` | `terraform apply` from `infra/terraform/` |

## ANSIBLE ROLE MAP

| Role | Purpose | Key Vars | Templates |
|------|---------|----------|-----------|
| `node_bootstrap` | Base packages, Python venv, kubectl, helm, Flux CLI | — | — |
| `unattended_upgrades` | `unattended-upgrades` apt config (security origins; reboot via Kured) | `unattended_upgrades_enable`, `unattended_upgrades_auto_reboot` | `20auto-upgrades.j2`, `50unattended-upgrades.j2` |
| `k3s_server` | Install K3s, fetch kubeconfig | `kubernetes_vip`, `kubernetes_tls_sans` | — |
| `k8s_bootstrap` | Flux operator + Tailscale OAuth secret + flux-substitutions ConfigMap; optional K3s apiserver OIDC + Headlamp RBAC (`k3s_apiserver_oidc.yaml`) | `flux_components_path`, `secrets/.env` (Tailscale); `group_vars/all.yaml` (OIDC + RBAC) | — |
| `tailscale_agent` | Install + OAuth-authenticate Tailscale client | `tailscale_tags`, `tailscale_hostname` | — |
| `cluster_health` | Verify K8s nodes, pods, Flux, disk usage | `fail_on_issues: false` | — |
| `wazuh_agent` | Install + register Wazuh agent on host | `wazuh_manager_ip`, `wazuh_manager_port` | `wazuh-agent.conf.j2`, `wazuh-agent.service.j2` |
| `wazuh_certs` | Generate Wazuh TLS certs, create K8s secrets | `certs_dir` | — |
| `haproxy_keepalived` | HAProxy + Keepalived for K8s API HA | `kubernetes_vip` | `haproxy.cfg.j2`, `keepalived.conf.j2` (uses `.yaml` extensions) |
| `proxmox` | Create Debian/Alpine cloud-init VM templates on Proxmox | `debian_vmid`, `alpine_vmid` | — |
| `nessus` | Install Nessus, activate license, create+launch scan | `nessus_activation_code`, `scan_targets` | — |

## ROLE DEPENDENCY CHAIN

```
node_bootstrap → unattended_upgrades → k3s_server → k8s_bootstrap → cluster_health
                                    ├── tailscale (creates K8s Secret)
                                    └── flux (rsyncs manifests, applies)
wazuh_certs (standalone, needs kubernetes.core)
wazuh_agent (standalone)
haproxy_keepalived (standalone, needs k3s_masters group)
proxmox (standalone)
nessus (standalone, runs on localhost)
```

## PLAYBOOK → ROLE MAPPING

| Playbook | Hosts | Roles |
|----------|-------|-------|
| `k8s-server.yaml` | k3s_masters | node_bootstrap → unattended_upgrades → k3s_server |
| `k8s-bootstrap.yaml` | k3s_masters | k8s_bootstrap |
| `k8s-healthcheck.yaml` | k3s-master-1 | cluster_health |
| `tailscale-agent.yaml` | k3s_masters | tailscale_agent |
| `wazuh-agent.yaml` | all | wazuh_agent |
| `haproxy.yaml` | haproxy_nodes | haproxy_keepalived |
| `nessus.yaml` | localhost | nessus |
| `proxmox.yaml` | proxmox | proxmox |
| `generate-wazuh-certs.yaml` | localhost | wazuh_certs |

## VAGRANT VM TOPOLOGY

| VM | Box | IP | Enabled | Provisioners |
|----|-----|----|---------|-------------|
| k3s-master-1 | ubuntu/jammy64 | 192.168.222.10 | **Yes** | k8s-server → k8s-bootstrap → wazuh-agent (if `wazuh_agent_provision: true` in `vm_resources.rb`) |
| k3s-worker-{1-3} | ubuntu/jammy64 | .11-.13 | No | — |
| haproxy-{1,2} | ubuntu/jammy64 | .5, .6 | No | haproxy.yaml |
| pfsense | ksklareski/pfsense-ce | .1 | No | copies pfsense-config.xml |
| nessus | ubuntu/jammy64 | .20 | No | nessus.yaml |

Network: `192.168.222.0/24` on VirtualBox intnet `k3s-lan`. Optional NAT forward for the K3s API: set `forward_api_port: true` in `vm_resources.rb` (uses `api_host_port`, default **16443** → guest `6443` on `127.0.0.1`). Default is **no** forward; kubeconfig targets the intnet VIP or `kubeconfig_api_host` (MagicDNS) for Tailscale / routed access.

## ANTI-PATTERNS

- **Vagrant uses `ansible_local`** — runs inside VM via `/vagrant` mount, not from host
- **No Ansible Vault** — secrets are plain files in `secrets/`, looked up at runtime
- **Proxmox password hardcoded** in `group_vars/proxmox.yaml` — should use vault
- **Wazuh NodePorts hardcoded** in `vagrant/vms/k3s_master.rb` (31514, 31515)
- **No tags on most roles** — only `k3s_server` has tags (`k3s`, `k3s-validate`)

## NOTES

- **Inventory path quirk**: `ansible.cfg` defaults to `inventory/hosts.yaml` (Proxmox multi-node), but Makefile always specifies inventory explicitly
- **Secret paths use `playbook_dir`** with relative `../../../secrets/` — fragile if playbook location changes
- **Terraform state is local** — no remote backend. `.tfstate` is gitignored
- **`flux.tf` and `ansible_control_node.tf` are commented out** — abandoned in favor of Ansible-only path
- **`run-tailscale-agent.sh`** exists as a convenience wrapper for running from WSL
- **Vagrant SSH “hang” / timeout**: If the log shows **`Fixed port collision for 22 => 2222`**, another VM or process already uses host **2222**; Vagrant’s **auto_correct** moves SSH to another port and `vagrant.exe` (especially from WSL) often never connects reliably. This repo **pins NAT SSH** to **`ssh_host_port`** (default **22022** + master index, `id: "ssh"`, `auto_correct: false`). Change **`ssh_host_port`** in `vm_resources.rb` if that port is busy. **`skip_disk_resize: false`** restores **60GB** disk grow (first boot after destroy can still take a long time — use **`VAGRANT_BOOT_GUI=1`** to watch the guest).

## WSL + VAGRANT WORKFLOW

Running Vagrant from WSL requires special handling because VirtualBox runs on Windows.

### How it works

The Makefile auto-detects WSL via `WSL_DISTRO_NAME` env var and:
1. Uses `vagrant.exe` instead of `vagrant`
2. Sets `VAGRANT_WSL_ENABLE_WINDOWS_ACCESS=1`
3. Syncs the project from WSL ext4 to `/mnt/d/work/homelab` (DrvFs) before each Vagrant command
4. Runs `vagrant.exe` from the DrvFs copy so VirtualBox shared folders work

### Why the sync is needed

VirtualBox shared folders require host paths on a DrvFs-mounted filesystem (e.g., `/mnt/c/`, `/mnt/d/`). WSL's native ext4 filesystem (`/home/...`) is NOT DrvFs and will fail with: `The host path of the shared folder is not supported from WSL`.

### Commands (from repo root in WSL)

```bash
make status            # Inspect state before choosing a startup action
make vagrant-vm        # Start k3s-master-1 without provisioners
make vagrant-cluster   # Full provisioning; cold start can prune tagged Tailscale devices

make provision       # Sync + re-run all provisioners
make ssh             # SSH into k3s-master-1
make halt            # Stop all VMs
make destroy         # Destroy all VMs
```

### Accessing the cluster

With `forward_api_port: false` (default), provisioning writes `https://<kubeconfig server>:6443` into `secrets/kubeconfig`, where the server is the first master intnet IP (`192.168.222.10` by default) or `kubeconfig_api_host` if set (use your node’s MagicDNS name when that is how you reach the API). Reachability from your laptop assumes Tailscale subnet routes and/or the node on the tailnet. Enable `forward_api_port: true` if you want localhost NAT instead.

- **From Windows** (kubectl.exe, FreeLens, etc.): works directly — `localhost` resolves to the VirtualBox host
- **From WSL**: `localhost` is WSL's own loopback, NOT Windows. Use `kubectl.exe` with a Windows path, or route through the WSL gateway IP (`ip route show default | awk '{print $3}'`)
- **Kubeconfig location**: provisioning saves to `secrets/kubeconfig` (via shared folder at `D:\work\homelab\secrets\kubeconfig`). Copy to `C:\Users\<user>\.kube\config` for default kubectl/FreeLens access. Copy from `D:\` not from WSL ext4 to avoid byte corruption.

### Key variables for ansible_local provisioners

The Vagrant provisioners pass `vagrant_run: true` via `extra_vars`. Ansible roles use this to:
- Use local `copy` instead of `synchronize` for Flux manifests (no SSH key needed)
- Skip host-side secret file lookups

### Tailscale operator hostnames (`tailscale-operator-1`)

Recreating the VM leaves **offline** operator devices on your tailnet; the next operator registers as `tailscale-operator-1`, etc.

**Automatic (host):** Before `vagrant up`, **`make vagrant-cluster`** runs `scripts/tailscale-prune-devices.sh` with tags `tag:k8s-operator` and `tag:k8s` **only when the target VM is not already running** (so live cluster devices are not deleted). Before **`make remote-cluster`**, **`scripts/tailscale-prune-cold-remote.sh`** runs the same prune **only when K3s is not yet installed** on the SSH target (skipped on re-runs). Requires `secrets/.env` with OAuth that can **remove devices**; remote path fails the play if prune fails (`tailscale_prune_fail_on_error`). On Windows hosts, the Makefile invokes scripts via **WSL** (`/mnt/d/work/homelab`); override tags with `make vagrant-cluster TAILSCALE_PRUNE_TAGS="tag:a tag:b"` if needed.

**Automatic (in-cluster):** The `k3s_server` role runs the Tailscale API prune when **`/etc/rancher/k3s/k3s.yaml` is not present yet** (first K3s install). `k8s_bootstrap` runs the same prune **before** Tailscale manifests when the **`tailscale` namespace does not exist yet** (typical cold start / VM recreate). That clears stale operator/proxy devices so MagicDNS names are free. **Immediately after that prune**, bootstrap re-runs **`ensure-online`** on the host (host uses `tag:k8s-operator` and is deleted by the same prune that ran after `k8s-server` registered it). Skips on later bootstrap when the namespace exists. Set `tailscale_prune_enabled: false` to disable. OAuth must allow **device removal**; otherwise the playbook logs and continues.

**Automatic (every bootstrap — prevents `-1`/`-2` growth):** `k8s_bootstrap` always runs `scripts/tailscale-prune-devices.sh --k8s-operator-duplicates` (conservative: keeps the **newest** device per base name, deletes only **older duplicates offline > `tailscale_prune_duplicate_stale_minutes`**, default 5). This runs on **re-runs too** (namespace exists), so accumulated ghost `tailscale-operator-1/-2`, `dex-1`, etc. are cleaned without touching the live device. The OIDC heal (`tailscale-heal-stale-proxies.yaml`) runs the same duplicates prune before recycling proxies, and triggers when the IdP hostname resolves to an **offline** device (reachability pre-check), not only when DNS fails. To fully reclaim a base name already taken by a live `-N` device, reset its state (`scripts/fix-tailscale-stale-state.sh`) so it re-registers.

**Manual:** Run `scripts/tailscale-prune-devices.sh` (see `--help`) with `bash`, `curl`, `jq`, and `secrets/.env` if you need a one-off outside `make vagrant-cluster`.

### Known issues

- **Wazuh agent provisioner**: off by default (`wazuh_agent_provision: false` in `vm_resources.rb`). When enabled, it may fail on first run until Flux deploys Wazuh; re-run `make provision` after reconciliation.
- **kubernetes.core.k8s module**: reads kubeconfig at Ansible parse time, before `become` escalation. The `k8s_bootstrap` role copies kubeconfig to `{{ bootstrap_kubeconfig_path }}` (default: `/tmp/k3s-kubeconfig.yaml`) with `0644` permissions to work around this.
