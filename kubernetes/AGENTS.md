# KUBERNETES — Flux GitOps Manifests

## OVERVIEW

267 YAML files organized as Kustomize base/overlays for Flux GitOps. Flux reconciles the `dev` branch every 10s from `kubernetes/clusters/homelab/`.

## STRUCTURE

```
kubernetes/
├── clusters/
│   ├── homelab/
│   │   ├── flux-system/          # GitRepository + Kustomization + FluxInstance
│   │   └── kustomization.yaml    # → ../../infrastructure/overlays/dev + ../../apps/overlays/dev
│   └── production/               # INACTIVE — future production cluster scaffold
├── infrastructure/   # Core infra + Security + Monitoring (17 components)
│   ├── tailscale/, reloader/, headlamp/, ... (9 former core)
│   ├── wazuh/, kyverno/, falco/, ... (7 former security)
│   ├── loki-stack/ (1 former monitoring)
│   └── overlays/
│       ├── dev/kustomization.yaml  # Unified gate — controls what's active
│       └── prod/                   # Placeholder for production
└── apps/             # User-facing applications (6 components)
    ├── homepage/, adguard/, gitea/, ...
    └── overlays/
        ├── dev/kustomization.yaml
        └── prod/                   # Placeholder for production
```

## RECONCILIATION FLOW

```
GitRepository (dev branch, 10s poll)
  → Kustomization (homelab, 1m interval)
    → clusters/homelab/kustomization.yaml
      → infrastructure/overlays/dev + apps/overlays/dev
        → Each component's base/ (namespace + HelmRepository + HelmRelease or raw manifests)
```

PostBuild: `DOMAIN` variable substituted from `flux-substitutions` ConfigMap (created by Ansible).

## WHERE TO LOOK

| Task | Location | Notes |
|------|----------|-------|
| Add new component | `infrastructure/<name>/base/` + `infrastructure/<name>/overlays/dev/` or `apps/<name>/base/` + `apps/<name>/overlays/dev/` | Follow Helm or raw manifest pattern below |
| Enable/disable component | `infrastructure/overlays/dev/kustomization.yaml` or `apps/overlays/dev/kustomization.yaml` | Comment/uncomment resource line |
| Add Kyverno policy | `infrastructure/kyverno/base/policies/` | Add YAML, then reference in policies/kustomization.yaml |
| Flux bootstrap config | `clusters/homelab/flux-system/` | FluxInstance, GitRepository, Kustomization |
| Wazuh certificates | `infrastructure/wazuh/overlays/dev/secret-files/` | indexer-certs/ and dashboard-certs/ |
| Wazuh secrets | `infrastructure/wazuh/overlays/dev/*.secret.yaml` | 5 base64-encoded Secrets |
| App secrets | `apps/<name>/overlays/dev/*.secret.yaml` | Per-app secret files |

## COMPONENT PATTERN (Helm-based)

Every Helm component follows this exact structure:

```
<component>/
├── base/
│   ├── kustomization.yaml    # namespace: <name>, resources: [namespace, helm-repo, helm-release]
│   ├── namespace.yaml        # Namespace with app.kubernetes.io/name label
│   ├── helm-repository.yaml  # HelmRepository CR (namespace-scoped)
│   └── helm-release.yaml     # HelmRelease CR referencing local HelmRepository
└── overlays/
    └── dev/
        └── kustomization.yaml  # resources: [../../base] + optional patches/secrets
```

## COMPONENT PATTERN (Raw manifests — e.g., Homepage)

```
<component>/
├── base/
│   ├── kustomization.yaml    # namespace: <name>, resources: [all manifests]
│   ├── namespace.yaml
│   ├── deployment.yaml       # Security context: runAsNonRoot, UID 1000, drop ALL
│   ├── service.yaml
│   ├── ingress.yaml
│   ├── configmap.yaml
│   └── rbac.yaml
└── overlays/dev/
    └── kustomization.yaml
```

## ACTIVE COMPONENTS

### Infrastructure (11 active of 17 in dev overlay)

#### Core (5 of 9 active)

| Component | Type | Status |
|-----------|------|--------|
| **tailscale** | HelmRelease | Active |
| **reloader** | HelmRelease | Active |
| **headlamp** | HelmRelease + OIDC RBAC | Active — Pocket ID OIDC; see `docs/headlamp/README.md` |
| **kured** | HelmRelease | Active (reboot window 03:00–05:00 UTC) |
| **prometheus** | HelmRelease (kube-prometheus-stack) | Active |
| netdata | HelmRelease | Commented |
| nginx-ingress | HelmRelease | Commented |
| traefik | HelmRelease | Commented |
| keda | HelmRelease | Commented |

#### Security (6 of 7 active in dev overlay)

| Component | Type | Purpose |
|-----------|------|---------|
| wazuh | HelmRelease | SIEM — **commented out** in dev overlay (heavy) |
| **kyverno** | HelmRelease | Policy engine (Flux: `kyverno-operator` + `kyverno-policies`) |
| **falco** | HelmRelease | Runtime syscall monitoring |
| **falcosidekick** | HelmRelease | Falco → Loki |
| **kubescape** | HelmRelease | Scheduled config + vuln scans |
| **trivy-operator** | HelmRelease | CIS compliance (replaces kube-bench) |
| **policy-reporter** | HelmRelease | Policy violation UI |

#### Former Monitoring (1 of 1 — active)

| Component | Type | Status |
|-----------|------|--------|
| **loki-stack** | HelmRelease | Active |

### Apps (2 of 6)

| Component | Type | Status |
|-----------|------|--------|
| **homepage** | Raw manifests | Active |
| **pocket-id** | Raw manifests + OIDC sync CronJob | Active — IdP for Grafana, Headlamp, Policy Reporter |
| adguard | Raw manifests | Commented |
| gitea | Raw + HelmRelease | Commented |
| authentik | HelmRelease | Commented (replaced by pocket-id) |
| nextcloud | HelmRelease | Commented |
| seafile | Raw manifests | Commented |

## KYVERNO POLICIES (16 available, 9 enabled — all Audit)

| Policy | Enabled | Enforces |
|--------|---------|----------|
| **require-labels** | yes | `app.kubernetes.io/name` on workloads |
| **require-resource-limits** | yes | CPU + memory limits/requests on all containers |
| **require-security-context** | yes | runAsNonRoot, drop ALL caps, readOnlyRootFS, seccomp |
| **prevent-privileged-containers** | yes | `privileged: true` (exempts `kured` ns) |
| **prevent-latest-tag** | yes | Disallows `:latest` image tags |
| **pod-security-baseline-standards** | yes | K8s PSS baseline profile |
| **detect-non-flux-objects** | yes | Flags resources missing Flux labels |
| **verify-flux-git-repositories** | yes | `flux-system` GitRepository → `github.com/ajdann/*` |
| **verify-flux-images** | yes | Cosign verification for Flux controller images |
| auto-add-security-context | no | Mutates workloads (not audit-only) |
| require-network-policy | no | Namespace label only, not a real NetworkPolicy |
| pod-security-restricted | no | Enable after baseline backlog is cleared |
| podsecurity-subrule-* | no | Upstream samples with hardcoded exemptions |
| verify-flux-sources-in-cel | no | Placeholder `myorg` URLs |

Violations are reported only (`validationFailureAction: Audit`). Review in Policy Reporter UI. List in `infrastructure/kyverno/base/policies/kustomization.yaml`.

## SECRETS MANAGEMENT

- **SOPS + Age** — sensitive app secrets in `overlays/dev/*.secret.enc.yaml` (see `docs/SOPS.md`); plaintext `*.secret.plain.yaml` is gitignored
- **Tailscale OAuth** — created by Ansible (not in this directory)
- **Wazuh certs** — stored in `infrastructure/wazuh/overlays/dev/secret-files/` (18 cert files)
- **Wazuh credentials** — 5 Secret files in `infrastructure/wazuh/overlays/dev/`
- **Legacy plaintext** — some disabled apps still have `*.secret.yaml` in overlays; gitleaks scans dev overlays (only SOPS ciphertext files are allowlisted)

## ANTI-PATTERNS

- **Never put real secrets in base/** — secrets in `overlays/dev/` (prefer `*.secret.enc.yaml` via SOPS)
- **Don't create HelmRepository in a different namespace** than its HelmRelease — always co-locate
- **Don't skip namespace.yaml** — every component creates its own namespace
- **Don't use cluster-wide HelmRepository** — each component scopes its own

## NOTES

- **Flux uses FluxInstance CR** (Flux Operator pattern), not `flux bootstrap`
- **`clusters/homelab/kustomization.yaml`** references `../../infrastructure/overlays/dev` and `../../apps/overlays/dev` — the real content lives in those directories
- **`clusters/production/`** is scaffolded but INACTIVE — future production cluster placeholder
- **Kustomize `force: true`** is set on root Kustomization — forces apply even on immutable field changes
- **`prune: true`** — Flux garbage-collects resources removed from Git
- **Wazuh is the most complex component** — has sub-directories for indexer_stack, wazuh_managers, certs, plus secretGenerator for TLS
