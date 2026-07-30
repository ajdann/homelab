# Research & findings

Deep-dives, investigations, and decisions — the "why" behind non-obvious choices, and issues worked
around. Unlike the topic docs (which describe what *is* deployed), these capture context that would
otherwise be lost.

| Note | Summary |
|------|---------|
| [cilium-gateway-api-findings.md](cilium-gateway-api-findings.md) | Why the Cilium Gateway API was abandoned in favour of Envoy Gateway (co-located envoy → backend bug on a single node). |
| [security-observability.md](security-observability.md) | Epic for edge-to-pod security **visibility & detection**: per-hop dashboards + traffic-path map (Option A Grafana, Option B bespoke app), phased with deferred features. |
| [security-hardening.md](security-hardening.md) | Living tracker/roadmap for tightening the homelab (pre-public-exposure + multi-user): done/in-progress/planned, host-firewall audit→enforce runbook, egress-lockdown plan, public go-live checklist. |
| [build-backlog.md](build-backlog.md) | **Ready-to-implement specs** for deferred work (goal/prereqs/files/steps/validation): k3s off-node backups, external port-scan CronJob, Alertmanager receiver, GeoIP enrichment activation, edge hardening. |
| [agentic-workflow-findings.md](agentic-workflow-findings.md) | Plan for a self-hosted agentic dev pipeline (chat → issue → agent PR → agent review → human merge → Flux); tool comparison (Aider/OpenHands/Claude Code, Hermes/OpenClaw, kagent), LiteLLM for local-model portability, and how to safely extend agents to whole-server (Ansible/OS) work via blast-radius tiering + disposable multi-VM sandboxes. |

Add new findings here as `<topic>-findings.md` (or similar). Keep them dated and link the relevant
manifests/tasks.
