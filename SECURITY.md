# Security posture

This homelab is built **assume-breach**: the goal is that an attacker who gets code execution in a
public-facing workload **cannot** break out to the node, steal cluster credentials, move laterally, or
exfiltrate data. Controls are layered (defense-in-depth), GitOps-enforced, and rolled out **audit-first**
behind a validation harness so tightening never silently breaks the platform.

**Visual overview:** [docs/security-architecture.md](docs/security-architecture.md) — layered defense,
ingress paths, assume-breach containment, and the detection pipeline as diagrams (render on GitHub).

**Compliance mapping:** [docs/compliance-mapping.md](docs/compliance-mapping.md) — controls mapped to
CIS Kubernetes Benchmark / NSA-CISA Hardening Guidance / Pod Security Standards, with live Trivy scores.

Living detail lives in [docs/research/security-hardening.md](docs/research/security-hardening.md) (the
enforcement tracker) and [docs/research/security-observability.md](docs/research/security-observability.md)
(detection + traffic-path visibility). This file is the top-level summary.

## Threat model → controls

| Attack step (assume-breach) | Control |
|-----------------------------|---------|
| Initial RCE on a public service | edge auth (Dex OIDC) + WAF (CrowdSec AppSec) + rate limiting *(planned)* |
| Container → node breakout | **Pod Security Admission** (restricted/baseline) + Kyverno security policies |
| Steal ServiceAccount token → K8s API | `automountServiceAccountToken: false` + minimal RBAC + apiserver egress-deny *(per-app, in progress)* |
| Lateral movement across namespaces | per-namespace **default-deny ingress** (Cilium) |
| Read secrets | SOPS at rest + RBAC-restricted reads |
| Exfiltrate / C2 | per-namespace **default-deny egress** (Cilium) |

## Defense layers (as deployed)

Two distinct paths — see [docs/networking.md](docs/networking.md):

- **Host / public edge**: `eth0` → **nftables backstop** (default-deny public NIC; only SSH + Tailscale
  underlay + ICMP) → **CrowdSec** (log-driven IDS/IPS, bans via its own nftables table) → **Cilium Host
  Firewall** (eBPF, enforcing ingress default-deny on the host endpoint).
- **App ingress**: tailnet-only today — `tailscale serve :443` → **Envoy Gateway** (TLS + routing) →
  **Cilium NetworkPolicy** → Service/Pod.

| Layer | Control | Status |
|-------|---------|--------|
| Edge firewall | nftables backstop (Ansible `host_firewall`) | enforced |
| Host IDS/IPS | CrowdSec engine + nftables bouncer | enforced |
| Host firewall | Cilium Host Firewall (`hostFirewall` + host CCNP) | **enforcing ingress** |
| Pod admission | Pod Security Admission (per-namespace tiering) | restricted/baseline enforced; see tracker |
| Pod admission | Kyverno security policies (+ PolicyExceptions) | Enforce for baseline, privileged and security context checks, subject to exclusions and PolicyExceptions |
| Network (ingress) | Cilium `CiliumNetworkPolicy` default-deny per ns | enforced (app/security ns) |
| Network (egress) | Cilium default-deny egress per ns | enforced (app/security ns); extending |
| Secrets | SOPS + Age | enforced |
| Policy/compliance | Trivy Operator (CIS/NSA/PSS), Policy Reporter | enforced (audit) |
| Runtime detection | Falco (+ Falcosidekick → Loki) | enforced |
| Supply chain | Cosign verification of Flux images; Renovate | partial |

## Detection & observability

Loki + Grafana + Prometheus as a K8s-native SIEM. Dashboards: Envoy access-log detection (401/403/404,
top IPs/paths), nftables backstop counters, CrowdSec, Falco, Hubble flows, and a traffic-path overview.
Kubernetes API audit logs → Loki and real Alertmanager notifications are on the roadmap.

## Methodology

- **Audit-first**: every deny (PSA, Kyverno, NetworkPolicy, host firewall) is observed in warn/audit mode
  and validated before it enforces.
- **Validation harness**: [`scripts/security-smoke-test.sh`](scripts/security-smoke-test.sh) runs before and
  after each change (positive health + guardrail deny checks); regressions fail the run.
- **GitOps**: everything is declarative and reconciled by Flux; changes are reversible via git.
- **Reboot-safe**: enforced tiers/exceptions are complete so a Kured node reboot never wedges a workload.

## Roadmap

Phased program (blast-radius order): containment (PSA/Kyverno enforce, SA/RBAC, egress) → edge security
(auth/WAF/rate-limit) → detection/SIEM maturity → supply chain → AI-workload sandboxing → platform/OS
hardening + DR. Tracked in [docs/research/security-hardening.md](docs/research/security-hardening.md).
