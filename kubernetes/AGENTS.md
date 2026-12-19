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

## CHECK DESIRED STATE

Paths below are relative to kubernetes/. Follow resources from clusters/homelab/kustomization.yaml.
- Check apps/overlays/dev/kustomization.yaml and infrastructure/overlays/dev/kustomization.yaml for enabled resources. A component directory alone does not enable deployment.
- Inspect clusters/homelab/flux-system/*-kustomization.yaml for separately reconciled components such as Cilium, Tailscale and Kyverno.
- Follow infrastructure/kyverno/policies/kustomization.yaml to ../base/policies and check each referenced policy for its actual enforcement mode and exceptions.
- Report runtime health only when verified against the intended cluster. Otherwise label the result as Git desired state.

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
