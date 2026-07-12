# Research & findings

Deep-dives, investigations, and decisions — the "why" behind non-obvious choices, and issues worked
around. Unlike the topic docs (which describe what *is* deployed), these capture context that would
otherwise be lost.

| Note | Summary |
|------|---------|
| [cilium-gateway-api-findings.md](cilium-gateway-api-findings.md) | Why the Cilium Gateway API was abandoned in favour of Envoy Gateway (co-located envoy → backend bug on a single node). |
| [traffic-path-map.md](traffic-path-map.md) | Proposal for an interactive edge-to-pod traffic-path map (nftables → CrowdSec → Gateway → Cilium). Option A (Grafana path dashboard) near-term; Option B (bespoke app) future. |
| [security-hardening.md](security-hardening.md) | Living tracker/roadmap for tightening the homelab (pre-public-exposure + multi-user): done/in-progress/planned, host-firewall audit→enforce runbook, egress-lockdown plan. |

Add new findings here as `<topic>-findings.md` (or similar). Keep them dated and link the relevant
manifests/tasks.
