# Setup

## Requirements

**Remote (primary):** SSH to the cluster node, [Ansible](https://www.ansible.com/), [Make](https://www.gnu.org/software/make/) (or `scripts/*.ps1` on Windows).

**Local demo:** [Vagrant](https://www.vagrantup.com/) + [VirtualBox](https://www.virtualbox.org/).

## Secrets

```bash
cp .env.example .env
# TAILSCALE_CLIENT_ID, TAILSCALE_CLIENT_SECRET, TAILSCALE_DOMAIN
# GITHUB_PERSONAL_ACCESS_TOKEN — fine-grained PAT, homelab repo, Contents read-only (Flux clone)
```

Populate `secrets/` (gitignored): `vm_user`, `vm_ssh_private_key`; for Proxmox also `proxmox_api_password`.

**Remote target:** pick an inventory under `infra/ansible/inventory/` (`home-lan`, `contabo`, …). See `make list-inventories`. Example:

```bash
make remote-cluster INVENTORY=contabo
# or set HOMELAB_INVENTORY=contabo in secrets/.env
```

Tailscale OAuth and ACL: [tailscale.md](tailscale.md).

## Bootstrap

```bash
make remote-cluster INVENTORY=contabo   # or: make contabo-cluster
make proxmox-cluster                  # Terraform VM + remote-cluster
make vagrant-cluster                  # Local VirtualBox demo
```

### Contabo one-command redeploy

Prerequisites (once per machine, not part of the deploy run):

1. Fresh Ubuntu on the VPS, SSH as `root` with `secrets/vm_ssh_private_key` authorized.
2. `secrets/.env` — `TAILSCALE_CLIENT_ID`, `TAILSCALE_CLIENT_SECRET`, `TAILSCALE_DOMAIN`, and `HOMELAB_INVENTORY=contabo`.
3. **Private Git repo:** `GITHUB_PERSONAL_ACCESS_TOKEN` in `secrets/.env` — fine-grained PAT with **homelab** only, **Contents: Read-only**.
4. Tailscale OAuth client allows **device deletion** (for cold-start MagicDNS prune).
5. `infra/ansible/inventory/contabo.yaml` — correct `ansible_host` / `kubernetes_vip` if the IP changed.

From **WSL** at the repo root:

```bash
make contabo-cluster
```

This runs automatically: stale Tailscale device prune (cold VM only) → K3s + host Tailscale → full Flux/homelab wait → node `tailscale serve` → Envoy Gateway + Dex/apiserver OIDC → healthcheck. Expect **30–60 minutes**. No manual `fix-tailscale-stale-remote` or OIDC skip flags on a clean VM.

For iterative fixes on an existing cluster, use `make remote-k3s-bootstrap` (faster, skips full homelab wait).

## Service URLs

Apps are served at `*.home.lab` (`${DOMAIN}`) through the Envoy Gateway behind the node's kernel Tailscale.
Add a hosts-file entry mapping the app names to the node's tailnet IP, and install the local CA — see
[networking.md](networking.md) and [certificates.md](certificates.md).

| Service | URL |
|---------|-----|
| Homepage | `https://homepage.home.lab` |
| Grafana | `https://grafana.home.lab` |
| Headlamp | `https://headlamp.home.lab` |
| Alertmanager | `https://alertmanager.home.lab` |
| Hubble | `https://hubble.home.lab` |
| Policy Reporter | `https://policy-reporter.home.lab` |
| Dex (OIDC) | `https://dex.home.lab` |

Login to Grafana / Headlamp / Policy Reporter is OIDC via **Dex** (`admin@homelab.local`) — see
[identity.md](identity.md).

## kubectl

After the Tailscale operator pod is running:

```bash
make kubeconfig-tailscale
kubectl --kubeconfig secrets/kubeconfig-tailscale get nodes
```

Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/kubeconfig-tailscale.ps1`

## Common commands

Run `make help` for the full list.

```bash
make healthcheck
make flux-set-branch BRANCH=feature/foo
make mcp-check
make ssh                    # Vagrant only
```

## GitOps

- Deploy branch: `dev` (`kubernetes/clusters/homelab/flux-system/gitrepository.yaml`)
- Feature branch: edit `branch:` in git, push, then `make flux-set-branch BRANCH=feature/...`
- YAML alone does not switch the live cluster — both steps are required.

Details: [.cursor/rules/git-workflow.mdc](../.cursor/rules/git-workflow.mdc)
