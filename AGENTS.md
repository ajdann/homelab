# PROJECT KNOWLEDGE BASE

**Generated:** 2026-03-15
**Commit:** fdc5194
**Branch:** feature/tailscale-auth-fix

## OVERVIEW

Kubernetes homelab: K3s cluster with Flux GitOps, Tailscale VPN, and defense-in-depth security stack (Falco, Kyverno, Kubescape, Nessus). Supports two workflows: remote node (Ansible over SSH) and local Vagrant.

## STRUCTURE

```
homelab/
├── infra/                # IaC: Ansible, Terraform (Proxmox), Vagrant VMs
│   ├── ansible/          # Playbooks, 10 roles, 3 inventories
│   ├── terraform/        # Proxmox VM provisioning (alternative path)
│   ├── vagrant/          # VM definitions, resources, helpers
│   ├── flatcar/          # Alternative: Flatcar Linux + kubeadm (not K3s)
│   │   └── butane.yaml
│   ├── pfsense/          # pfSense firewall export
│   │   └── pfsense-config.xml
│   └── Vagrantfile
├── kubernetes/           # Flux GitOps manifests
│   ├── clusters/
│   │   ├── homelab/      # Dev cluster entrypoint — reconciles infrastructure/ + apps/
│   │   └── production/   # INACTIVE — future production cluster scaffold
│   ├── infrastructure/   # Core infra + Security + Monitoring (17 components)
│   │   ├── tailscale/, reloader/, dashboard/, ... (9 former core)
│   │   ├── kyverno/, falco/, ... (7 former security)
│   │   ├── loki-stack/ (1 former monitoring)
│   │   └── overlays/
│   │       ├── dev/kustomization.yaml  # Unified gate — controls what's active
│   │       └── prod/                   # Placeholder for production
│   └── apps/             # User-facing applications (6 components)
│       ├── homepage/, adguard/, gitea/, ...
│       └── overlays/
│           ├── dev/kustomization.yaml
│           └── prod/                   # Placeholder for production
├── secrets/              # GITIGNORED — vm_user, SSH keys, .env, kubeconfig
└── makefile              # Thin wrapper: bootstrap, vagrant-up, healthcheck
```

## WHERE TO LOOK

| Task | Location | Notes |
|------|----------|-------|
| Remote cluster (SSH) | `make remote-cluster` | k8s-server + k8s-bootstrap + healthcheck |
| Proxmox fresh install | `make proxmox-cluster` | terraform apply + remote-cluster |
| Local Vagrant cluster | `make vagrant-cluster` | Vagrant up + in-VM provisioning |
| Add K8s component | `kubernetes/infrastructure/<name>/` or `kubernetes/apps/<name>/` | Follow base/overlays/dev pattern |
| Enable/disable component | `kubernetes/infrastructure/overlays/dev/kustomization.yaml` or `kubernetes/apps/overlays/dev/kustomization.yaml` | Comment/uncomment resource line |
| Flux branch (GitOps) | `kubernetes/clusters/homelab/flux-system/gitrepository.yaml` | Feature PR to dev, stable promotion from dev to main. |

| Add Ansible role | `infra/ansible/roles/<name>/` | tasks/, defaults/, vars/, handlers/ |
| Add Kyverno policy | `kubernetes/infrastructure/kyverno/base/policies/` | Then add to kustomization.yaml |
| Tailscale OAuth | `secrets/.env` → Ansible creates K8s Secret | See `.env.example` for format |
| Health check | `make healthcheck` | Runs cluster_health role |
| Cursor MCP / kubectl via Tailscale | `make kubeconfig-tailscale` | Writes `secrets/kubeconfig-tailscale`; run if missing before cluster debug |
| Cursor MCP health | `make mcp-check` | Reports missing uv, flux binary, kubeconfig, grafana token |
| Cursor MCP kubeconfig | `make kubeconfig-tailscale` | AI can run when `mcp-check` fails kubeconfig |
| Cursor MCP Grafana token | `make grafana-mcp-token` | AI can run when token empty; user installs uv + flux binary |
| CI workflows | `.github/workflows/` | yamllint, kubesec, kustomize-validate, trivy, gitleaks, checkov |

## CONVENTIONS

- **YAML**: 2-space indent, `---` document start, line-length disabled. See `.yamllint`
- **Ansible vars**: snake_case. Secrets via `lookup('file', ...)` from `secrets/` dir
- **K8s manifests**: `app.kubernetes.io/name` labels, resource name = app name, namespace = app name
- **K8s security context**: `runAsNonRoot: true`, UID 1000, `capabilities.drop: [ALL]`, `seccompProfile: RuntimeDefault`
- **Kustomize**: Every component follows `base/` + `overlays/dev/` pattern
- **Helm**: Namespace-scoped HelmRepository + HelmRelease per component
- **Inventory selection**: `INVENTORY=home-lan|contabo|…` for remote (`make list-inventories`), `vagrant.yaml` for local. `hosts.yaml` = Proxmox multi-node
- **Vagrant detection**: `vagrant_run: true` in inventory skips secrets lookups, uses `vagrant` user

## ANTI-PATTERNS (THIS PROJECT)

- **Never commit secrets** — `secrets/`, `.env`, `kubeconfig`, `age.key` are gitignored
- **K8s app secrets** — SOPS + Age in `**/overlays/dev/*.secret.enc.yaml` colocated per app (`docs/SOPS.md`). Gitleaks scans dev overlays; only `*.secret.enc.yaml` (ciphertext) is allowlisted
- **No `site.yaml`** — Makefile chains playbooks instead of a master playbook
- **Terraform Flux is commented out** — `infra/terraform/flux.tf` was abandoned in favor of Ansible bootstrap
- **Proxmox password hardcoded** in `group_vars/proxmox.yaml` and `terraform/provider.tf`

## UNIQUE STYLES

- **Dual workflow**: Same Ansible playbooks serve both remote node and Vagrant. Detected via `vagrant_run` flag
- **Ansible bootstraps Flux**: Rsyncs manifests to node then applies (not `flux bootstrap`). Unusual but intentional
- **Vagrant uses `ansible_local`**: Ansible runs inside VM, not from host. Playbooks accessed via `/vagrant` synced folder
- **FluxInstance CR** (not `flux bootstrap`): Uses Flux Operator pattern with `fluxInstance.yaml`
- **Flux postBuild substitutions**: `DOMAIN` variable injected from ConfigMap `flux-substitutions`
- **Security-first CI**: 6 GitHub Actions workflows, all security-focused (no build/deploy CI)

## COMMANDS

```bash
# Remote cluster (SSH: Proxmox, VPS, bare metal)
make remote-cluster

# Proxmox: VM + remote cluster
make proxmox-cluster

# Local Vagrant (VirtualBox)
make vagrant-cluster

# Health check
make healthcheck

# Tailscale kubeconfig for kubectl / Cursor MCP (if secrets/kubeconfig-tailscale missing)
make kubeconfig-tailscale

# Tailscale agent only (Vagrant in-VM)
make vagrant-tailscale

# Vagrant VMs up (no provision)
make up


# Terraform (Proxmox only)
cd infra/terraform && terraform apply

# See docs/agent-pr.md for the branch and review workflow.

```

## DOCUMENTATION

Apply [documentation review](docs/delivery-security.md#documentation-review) during planning and before handoff. Include affected docs in the change. Keep repository prose in English and distinguish configuration from observed runtime behavior.

## GIT / FLUX WORKFLOW

For code delivery use $agent-pr (see docs/agent-pr.md). Create a branch such as ci/pr-check-reports or fix/k3s-config from origin/dev before editing. Preserve unrelated work. Publish through the submit helper only for authorized PR tasks. Delegate independent read-only $security-review for the exact PR revision and recheck after changes. Leave merge to the owner.

Flux always tracks dev. Merging a feature PR into dev triggers reconciliation. Never push directly to dev or repoint Flux. Promote reviewed snapshots through dev to main separately.

## NOTES

- See docs/agent-pr.md for the review and deployment boundaries.

- **GitOps interval**: GitRepository polls every 10s, Kustomization reconciles every 1m
- Read kubernetes/AGENTS.md for desired state. Confirm live state separately when available.
- For multi-agent changes, assign one writer. Reviewers examine the same diff read-only and report evidence, impact and outstanding checks. Repeat affected checks after fixes.

- **`clusters/production/`** is scaffolded but INACTIVE — future production cluster placeholder
- **`kubeconfig` make target** referenced in README but missing from Makefile
- **Ansible collections required**: `community.general`, `community.proxmox`, `kubernetes.core` (see `requirements.yaml`)
