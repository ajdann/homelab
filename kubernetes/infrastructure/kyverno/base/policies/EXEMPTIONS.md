# Kyverno exemptions and exclusions (homelab)

The baseline, privileged container and security context checks enforce admission. Exclusions from these rules remove that protection. See [tests](../../../../../tests/admission/README.md). Check each remaining policy for Audit or Enforce.

Two mechanisms:

| Mechanism | Where | Effect |
|-----------|--------|--------|
| **Policy `exclude`** | In each `ClusterPolicy` | Resource never evaluated by that policy |
| **PolicyException** | `exceptions/*.yaml` | Matched resources skip specific policy rules (audit shows skip, not fail) |

---

## Report coverage

The 15-minute posture job lists [policy reports](https://kyverno.io/docs/guides/reports/)
and PolicyException objects across namespaces. Its service account can read full
objects. Only counts go to the `kyverno-summary` event in Loki. Totals include
all producers using the report API. An exception can cover many resources.
Inline exclusions are outside that count.

Compare the last snapshot with Policy Reporter and the exception list during
the final exercise. An empty list is inconclusive. A failed read emits
`unavailable` and fails the job. Review denied requests separately in K3s
audit logs because rejected objects may never appear in reports. To stop
collection revert the collector and its extra list permissions together.

## Global policy excludes (every policy)

These namespaces are excluded on most workload policies:

| Namespace | Reason |
|-----------|--------|
| `kube-system` | Platform components (CNI, CoreDNS, etc.); not homelab GitOps surface |
| `kube-public` | Kubernetes public metadata |
| `kube-node-lease` | Node heartbeat leases |

---

## Per-policy excludes (in ClusterPolicy YAML)

### `require-resource-limits`

| Target | Reason |
|--------|--------|
| **`tailscale`** | Ingress proxies are StatefulSets created by the Tailscale operator. `ProxyClass` container `resources` conflict with the operator’s default pod-level requests (`1m` CPU / `1Mi` memory), so StatefulSet creation fails validation. Until upstream supports pod-level overrides, the namespace is excluded. |

### `require-labels`

| Target | Reason |
|--------|--------|
| **`tailscale`** | Operator-managed Deployments/StatefulSets (proxies, nameserver) do not carry `app.kubernetes.io/name`; labelling is not practical on dynamically named `ts-*` workloads. Flux controllers are labelled via `fluxInstance.yaml` patches instead. |

### `require-security-context` and `prevent-privileged-containers`

| Target | Reason |
|--------|--------|
| **`tailscale`** | Operator-managed proxy pods; hardening is owned by Tailscale chart/ProxyClass, not homelab manifests |
| **`flux-system`** | Flux controllers installed by Flux Operator (`FluxInstance`); patching every controller Deployment is high churn for audit-only |
| **`kyverno`** | Policy engine auditing its own admission stack creates self-referential noise |

### `prevent-privileged-containers` and `podsecurity-subrule-baseline`

| Target | Reason |
|--------|--------|
| **`kured`** | Node reboot daemon needs elevated access (`privileged`, host paths, host PID). See [KURED_EXEMPTIONS.md](./KURED_EXEMPTIONS.md). |

### `podsecurity-subrule-baseline` (additional)

| Target | Reason |
|--------|--------|
| **`tailscale`** | Proxy pods use privileged init (`sysctler`), host networking, and capabilities required by the Tailscale operator — incompatible with Pod Security **baseline** without breaking MagicDNS ingress. |

### `detect-non-flux-objects`

| Target | Reason |
|--------|--------|
| **`kube-system`**, **`default`**, **`kube-public`**, **`kube-node-lease`** | Platform / default namespaces — not managed by homelab GitOps |
| **`flux-system`** | Flux controllers are installed by the Flux Operator (`FluxInstance`); they are GitOps machinery, not apps from `kubernetes/infrastructure` kustomize |

---

## PolicyException: `host-security-workloads`

**File:** `exceptions/host-security-workloads.yaml`  
**Applies to rules:** `require-security-context`, `prevent-privileged-containers`, `podsecurity-subrule-baseline`

Kyverno generates **autogen** rules for controllers (Deployment, StatefulSet, CronJob). Exceptions must list both base and autogen rule names.

| Match | Policies exempted | Reason |
|-------|-------------------|--------|
| Namespace **`falco`** (all workloads) | security-context, privileged, PSS baseline | Falco/Falcoctl needs kernel visibility, host paths, and privileged eBPF drivers — intentional for runtime security monitoring |
| Namespace **`falcosidekick`** (all workloads) | same | Event forwarder; chart hardening added in Git but namespace kept exempt for parity with Falco stack |
| Namespace **`kubescape`** (all workloads) | same | Kubescape operator / node-agent / host scanner need host visibility and privileged capabilities for CIS/compliance and image scans |
| Namespace **`trivy-system`** (all workloads) | same | Trivy Operator compliance/vuln scan jobs may need elevated access for CIS benchmarks (replaces kube-bench CronJob) |
| Namespace **`monitoring`** (all workloads) | same | Loki stack / Promtail / Grafana: host logs, init containers, writable roots — not practical to harden to homelab strict policy |
| Namespace **`prometheus`**, names **`*node-exporter*`** | same | DaemonSet needs host paths; AppArmor `unconfined` for systemd/D-Bus collector |

**Policy note:** `require-security-context` no longer requires `readOnlyRootFilesystem` (aligned with AGENTS.md — writable roots allowed for DBs/Grafana).

**Hardened in Git (chart values):** Homepage, Reloader, Headlamp, Policy Reporter, Authentik (server/worker/Postgres), Prometheus operator/kube-state-metrics, Falcosidekick container context.

---

## Removed / superseded

| Item | Notes |
|------|--------|
| **`resource-limits-tailscale` PolicyException** | Removed in favour of a **`tailscale` namespace exclude** on `require-resource-limits` (same outcome, simpler reports). |

---

## How to read Policy Reporter after exemptions

- **Namespace exclude** → no `fail` results for that policy in that namespace (ideal).
- **PolicyException** → results should show **skip** (if exceptions are enabled on Kyverno Helm chart: `features.policyExceptions.enabled: true`).
- **“19 fails” in a namespace** = sum of `fail` rows across all `PolicyReport` objects, not 19 policies.

---

## Adding a new exemption

1. Prefer **fixing the Helm chart / manifest** if homelab owns the workload.
2. If operator-owned (Tailscale, Flux child objects), use **namespace or name exclude** with a comment in this file.
3. If security tooling **requires** violation (Falco, Trivy scan jobs), use **PolicyException** and document why here.
4. For PSS policies, always include rule names: `baseline`, `autogen-baseline`, `autogen-cronjob-baseline` (and `autogen-*` variants as needed).
