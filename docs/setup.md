# Setup

## Requirements

**Remote (primary):** SSH to the cluster node, [Ansible](https://www.ansible.com/), [Make](https://www.gnu.org/software/make/) (or `scripts/*.ps1` on Windows).

**Local demo:** [Vagrant](https://www.vagrantup.com/) + [VirtualBox](https://www.virtualbox.org/).

## Secrets

```bash
cp .env.example .env
# TAILSCALE_CLIENT_ID, TAILSCALE_CLIENT_SECRET, TAILSCALE_DOMAIN
```

Populate `secrets/` (gitignored): `vm_user`, `vm_ssh_private_key`; for Proxmox also `proxmox_api_password`. Inventory: `infra/ansible/inventory/single-node.yaml`.

Tailscale OAuth and ACL: [tailscale.md](tailscale.md).

## Bootstrap

```bash
make remote-cluster      # SSH node — K3s + Flux + OIDC + healthcheck
make proxmox-cluster     # Terraform VM + remote-cluster
make vagrant-cluster     # Local VirtualBox demo
```

## Service URLs

Replace `<TAILSCALE_DOMAIN>` with your tailnet (from `.env`):

| Service | URL |
|---------|-----|
| Homepage | `https://homepage.<TAILSCALE_DOMAIN>` |
| Grafana | `https://grafana.<TAILSCALE_DOMAIN>` |
| Headlamp | `https://headlamp.<TAILSCALE_DOMAIN>` |
| Pocket ID | `https://pocket-id.<TAILSCALE_DOMAIN>` |

Pocket ID first login: `/setup` (admin + passkey) — [../kubernetes/apps/pocket-id/README.md](../kubernetes/apps/pocket-id/README.md).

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
