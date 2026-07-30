# PROJECT KNOWLEDGE BASE

**Generated:** 2026-03-15
**Commit:** fdc5194
**Branch:** feature/tailscale-auth-fix

## OVERVIEW

Kubernetes homelab: K3s cluster with Flux GitOps, Tailscale VPN, and defense-in-depth security stack (Wazuh SIEM, Falco, Kyverno, Kubescape, Nessus). Supports two workflows: remote node (Ansible over SSH) and local Vagrant.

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
│   │   ├── wazuh/, kyverno/, falco/, ... (7 former security)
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
| Flux branch (GitOps) | `kubernetes/clusters/homelab/flux-system/gitrepository.yaml` | **Always `dev`** — deploy-on-push; PRs go to `main`; no repointing. See `.cursor/rules/git-workflow.mdc` |
| Live-test a branch (rare) | `make flux-set-branch BRANCH=<branch>` | **Escape hatch only** — patches live GitRepository CR; always `flux-set-branch BRANCH=dev` after |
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

# Wazuh cert generation
bash kubernetes/infrastructure/wazuh/base/certs/indexer_cluster/generate_certs.sh

# Terraform (Proxmox only)
cd infra/terraform && terraform apply

# Flux: ESCAPE HATCH only — live-test a feature branch before merge, then return to dev
make flux-set-branch BRANCH=feature/my-topic
make flux-set-branch BRANCH=dev
```

## GIT / FLUX WORKFLOW

Flux **permanently tracks `dev`** → **pushing to `dev` deploys**. **Do not repoint** Flux. **PRs go to `main`**
(GitHub default branch + reviewed stable archive; not deployed).

```
push (you or the AI)  →  dev  →  cluster (Flux always on dev, deploy-on-push)
                            ↘  PR  →  main  (reviewed stable archive / default branch)
```

1. Work on `dev` → **push** → Flux deploys. Leave `gitrepository.yaml` on `branch: dev`. **No pre-deploy gate** (CI runs on push as a signal; `git revert` if bad).
2. Periodically **PR `dev → main`** to advance the reviewed stable/default branch (deploys nothing).
3. **Escape hatch (rare):** live-test a branch before pushing to `dev` — `make flux-set-branch BRANCH=<b>`, test, then **always** `make flux-set-branch BRANCH=dev`.

Full rules: `.cursor/rules/git-workflow.mdc`

## NOTES

- **Flux deploy branch:** `dev` in `gitrepository.yaml` — **always** (deploy-on-push; PRs go to `main`; no repointing; `flux-set-branch` is a rare escape hatch). See `.cursor/rules/git-workflow.mdc`
- **GitOps interval**: GitRepository polls every 10s, Kustomization reconciles every 1m
- **infrastructure/ has 11 active components** (2 core: Tailscale + Reloader, 7 security, 1 monitoring: loki-stack, 1 app). Others (dashboard, traefik, prometheus, etc.) are commented out in `kubernetes/infrastructure/overlays/dev/kustomization.yaml`
- **2 apps active** in `apps/`: Homepage + **Dex** (the OIDC IdP for Grafana/Headlamp/Policy Reporter, served via the Envoy Gateway at `dex.${DOMAIN}`). Others (pocket-id, authentik, adguard, gitea, nextcloud, seafile) commented out in `kubernetes/apps/overlays/dev/kustomization.yaml` — pocket-id/authentik superseded by Dex
- **All 7 security tools active** in infrastructure dev overlay
- **Only 1 of 16 Kyverno policies enabled** (`require-labels`). Rest available but commented out in `kubernetes/infrastructure/kyverno/base/policies/kustomization.yaml`
- **`clusters/production/`** is scaffolded but INACTIVE — future production cluster placeholder
- **`kubeconfig` make target** referenced in README but missing from Makefile
- **Ansible collections required**: `community.general`, `community.proxmox`, `kubernetes.core` (see `requirements.yaml`)
- **Wazuh NodePorts hardcoded**: 31514 (events), 31515 (registration) in Vagrant provisioner
