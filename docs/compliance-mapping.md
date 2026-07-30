# Compliance & control mapping

How this homelab's implemented controls map to industry hardening standards, with **live, measured**
compliance scores (not aspirational). Companion to [../SECURITY.md](../SECURITY.md) (posture),
[security-architecture.md](security-architecture.md) (diagrams), and the trackers in
[research/security-hardening.md](research/security-hardening.md).

Compliance is **continuously measured** by the Trivy Operator (config-audit + CIS/NSA/PSS compliance
reports), surfaced in Grafana (Security folder) and Policy Reporter. The numbers below are from the live
cluster; re-check them there rather than trusting this snapshot.

## Live posture (measured by Trivy Operator, 2026-07-27)

| Framework | Pass | Fail | Notes |
|-----------|------|------|-------|
| CIS Kubernetes Benchmark v1.23 | 103 | 13 | Most fails are k3s-managed / single-binary control-plane items that don't apply (see below) |
| NSA/CISA Kubernetes Hardening Guidance v1.0 | 18 | 9 | Remaining = alerting delivery + a few node/CIS items |
| Pod Security Standards - Baseline | 8 | 3 | Fails = the intentionally-privileged host workloads (falco/node-exporter/etc.) |
| Pod Security Standards - Restricted | 14 | 3 | Same privileged-workload exemptions |
| Trivy config-audit (workload misconfig) | - | 0 Critical / 60 High / 99 Med / 198 Low | 0 Critical; Highs tracked in the remediation backlog |

## NSA/CISA Kubernetes Hardening Guidance -> controls

The NSA/CISA guide has five pillars. Each is implemented here:

| NSA pillar | This homelab's controls |
|------------|-------------------------|
| **Kubernetes Pod Security** | PSA `restricted`/`baseline` enforced per namespace + Kyverno **Enforce** (`require-security-context`, `prevent-privileged-containers`, baseline); non-root, drop-ALL caps, seccomp `RuntimeDefault`, no privilege escalation; Trivy image/config scanning; `restrict-image-registries` + `prevent-latest-tag` (Audit) |
| **Network Separation & Hardening** | Cilium `CiliumNetworkPolicy` **default-deny ingress AND egress on 100% of namespaces**; nftables backstop (default-deny public NIC); Cilium Host Firewall (enforcing ingress); tailnet-only ingress via Tailscale + Envoy Gateway TLS; **Secrets encrypted at rest** (etcd) + SOPS/Age in git |
| **Authentication & Authorization** | Dex OIDC for apps + **kube-apiserver OIDC**; RBAC least-privilege (e.g. homepage secret-read removed); `automountServiceAccountToken: false` where the API isn't needed; no anonymous auth |
| **Log Auditing** | **K8s API audit log -> Loki** (CIS); Falco runtime detection -> Loki; CrowdSec decisions -> Loki; Envoy access logs -> Loki; Hubble flow visibility; Grafana dashboards + `homelab-security-alerts` PrometheusRule |
| **Upgrading & Application Security** | Flux GitOps (declarative, auditable, revertible) + Renovate; CI: gitleaks, trivy, kubesec, checkov, kustomize-validate; **cosign** keyless verification of Flux images (Kyverno `verify-flux-images`) |

## CIS Kubernetes Benchmark -> controls (key items)

| CIS area | Status / control |
|----------|------------------|
| 1. Control Plane config | k3s runs the control plane as a single binary with hardened defaults; many 1.x file-permission/flag checks are **NA** (no discrete manifests) -> counted as fails/skips by Trivy but not applicable |
| 2. etcd | `secrets-encryption: true` (encryption at rest); automatic etcd snapshots (every 12h, retain 5) |
| 3. Control Plane / RBAC | RBAC least-privilege; **API audit policy + audit log** (`/var/log/kubernetes/audit.log`); OIDC on the apiserver |
| 4. Worker node / kubelet | `protect-kernel-defaults: true` (+ required sysctls); kubelet via k3s hardened defaults |
| 5. Policies | Network policies (default-deny), PSA/PSS enforced, Kyverno policies, no privileged containers, image-registry restriction, secrets via SOPS + at-rest encryption |

**Why the 13 CIS fails are acceptable:** they are dominated by control-plane file/flag checks that assume a
kubeadm-style discrete manifest layout. k3s embeds the control plane in one process, so those checks have no
target and report as fail/NA. The substantive, applicable items (RBAC, audit, secrets encryption, kubelet
`protect-kernel-defaults`, network policies, pod security) are implemented.

## Pod Security Standards -> namespaces

PSA is applied per namespace (see [research/security-hardening.md](research/security-hardening.md) tiering):

- **`restricted` (enforce):** dex, homepage, blackbox-exporter, reloader.
- **`baseline` (enforce):** cert-manager, envoy-gateway-system, policy-reporter, tempo, falcosidekick,
  headlamp, gateway (`warn`/`audit: restricted` marks the gap).
- **`privileged`/exempt:** kube-system (CNI/CoreDNS), falco, kured, trivy-system (node-collector),
  prometheus (node-exporter), monitoring (promtail), tailscale - they legitimately need host access; forcing
  restricted breaks the CNI/agents. These are the PSS "fails" and are **documented exemptions**, mirrored by
  Kyverno `PolicyException`s.

## Residual gaps (honest)

- **CIS control-plane file/flag checks** - NA on k3s (single binary), not remediable without switching distro.
- **NSA alerting** - alert *rules* exist (`homelab-security-alerts`) but **delivery** is the `null` receiver;
  wire a real receiver (ntfy/Discord) to close it.
- **PSS privileged workloads** - accepted exemptions for host agents (falco, node-exporter, promtail, etc.).
- **Config-audit Highs (60)** - tracked; mostly missing explicit `securityContext` fields on infra charts
  (the same remediation backlog behind the Kyverno PolicyExceptions).
- **Supply chain** - cosign verification covers Flux images; extending to all workloads needs a Kyverno->
  sigstore egress opening (documented tradeoff).

## How to view live

- Grafana **Security** folder: Security Flow Map, Security & Network Cockpit, Trivy Operator, Falco.
- **Policy Reporter UI** - Kyverno policy results.
- `scripts/security-smoke-test.sh` - runtime verification of the deny guarantees.
