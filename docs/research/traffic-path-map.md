# Traffic-path map — interactive edge-to-pod topology (proposal)

Status: **proposal / future work**. Option A (Grafana-native path dashboard) is the near-term step;
Option B (bespoke interactive app) is the longer-term "wish" captured here for discussion.

## The wish

A single, interactive **network/security map** that shows the full request path in order:

```
Internet → nftables backstop → CrowdSec (+ firewall bouncer) → Envoy Gateway (Gateway API)
         → Cilium Host Firewall → Cilium NetworkPolicy → Service/Pod
```

Clicking any hop drills into that hop's **actual configuration** (e.g. the live nftables ruleset,
CrowdSec decisions, Gateway/HTTPRoutes, Cilium policies) **and its live traffic** (packets/bytes,
allows/drops, request rate/latency, bans). One place to answer "what is each layer doing, and what is
flowing through it right now?"

## Why no off-the-shelf tool does this

The path crosses **four independent data planes** with no shared model or shared flow identity:

- **nftables** — netfilter in the kernel (`nft`)
- **CrowdSec** — a userspace Go daemon with its own local API/DB
- **Envoy Gateway** — an L7 proxy (Prometheus metrics + access logs + traces)
- **Cilium host firewall / NetworkPolicy** — eBPF in the kernel (observed via Hubble)

Existing tools each cover one slice: **Hubble UI** maps in-cluster flows (not host nftables/CrowdSec);
**pfSense/ntopng** map the edge (not K8s); **Grafana** shows metrics (not a clickable topology with
per-hop rule drill-down). Stitching the host + cluster chain into one clickable diagram is a genuine gap.

What makes it tractable here: **the pipeline is fixed and known** (an ordered chain, not arbitrary
discovered topology), so this is a visualization + data-aggregation problem, not a general network-mapper.

## Every hop already exposes queryable data

| Hop | Config source (rules) | Traffic/health source |
|-----|----------------------|-----------------------|
| nftables backstop | `nft -j list ruleset` (table `inet homelab_backstop`) | per-rule packet/byte/`counter` (needs `nftables_exporter` + `counter` statements) |
| CrowdSec | `cscli decisions list -o json`, parsers/scenarios | metrics `:6060` (already scraped), `cscli metrics -o json`, GeoIP (GeoLite2) |
| Envoy Gateway | `Gateway` / `HTTPRoute` CRs (kube API) | `envoy_*` Prometheus (RED per route), access logs (Loki), traces (Tempo) |
| Cilium host firewall | `CiliumClusterwideNetworkPolicy/host-firewall` | Hubble host-endpoint flows/verdicts, `hubble_*` metrics |
| Cilium NetworkPolicy | `CiliumNetworkPolicy` (per ns) | Hubble drops, `hubble_*` metrics |
| Service/Pod | Deployments/Services (kube API) | kube-state-metrics, node-exporter |

Gaps to close for full coverage: **nftables has no exporter yet** (and the backstop rules currently
carry no `counter` statements), and the host-level rule text isn't queryable from the cluster.

## Option A — Grafana-native path dashboard (near-term, chosen)

- Draw the fixed chain with Grafana **Canvas** (or **Node Graph**): each hop is a node, colored live by
  throughput/health, with **data links** that jump to that hop's existing detail dashboard.
- Close the nftables gap by adding **`nftables_exporter`** (per-rule counters) and `counter` statements
  in the backstop ruleset.
- Show rule text via a Table/Text panel backed by Loki (periodically log `nft list ruleset` /
  `cscli decisions list`) or an Infinity datasource against a small JSON endpoint.
- Pros: ~80% of the vision, minimal custom code, fully GitOps/Flux-managed, reuses existing dashboards.
- Cons: "click → live rules" is approximate (links + panels), not a true interactive object model.

## Option B — bespoke "homelab netmap" app (future)

A small purpose-built app that delivers the exact experience: a rendered pipeline where clicking a node
shows its live rules + in/out traffic.

Proposed architecture:

- **Frontend**: React (or similar) rendering the fixed pipeline; nodes colored by live health; click →
  side panel with that hop's config + traffic.
- **Backend/aggregator**: a small service exposing per-hop endpoints that fetch:
  - nftables: from a privileged **node-agent** (DaemonSet/host) running `nft -j list ruleset` + counters
  - CrowdSec: LAPI / `cscli` (or the `:6060` metrics)
  - Envoy/Gateway: Prometheus + kube API (`Gateway`/`HTTPRoute`)
  - Cilium: kube API (policies) + Hubble Relay (flows) + Prometheus
- **Deployment**: under `kubernetes/apps/`, behind the Envoy Gateway + **Dex OIDC** (admin-only).
- **Security**: read-only RBAC; the node-agent needs host access for nftables (privileged) — scope tightly.

Cost/risks: real dev project (frontend + backend + node-agent + RBAC + auth); privileged host access for
nftables; keeping the fixed pipeline model in sync if the chain changes. Recommended only after Option A
proves the data sources and the value.

## Suggested phasing

1. **Option A** path dashboard + `nftables_exporter` (+ backstop `counter`s) — quick, maintainable.
2. Live with it; identify which drill-downs feel insufficient.
3. **Option B** app as a scoped follow-on, reusing the data endpoints identified in phase 1.

## Related

- Host firewall layers: [../security.md](../security.md#host-firewall-layered)
- Ingress flow: [../networking.md](../networking.md)
- Observability stack: [../observability.md](../observability.md)
- Cilium/Hubble decision context: [cilium-gateway-api-findings.md](cilium-gateway-api-findings.md)
