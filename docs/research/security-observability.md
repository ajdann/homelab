# Security observability & detection (edge-to-pod visibility)

The epic for **seeing and detecting** what happens across the homelab's security chain — the companion to
[security-hardening.md](security-hardening.md) (which tracks *enforcement*). It has two halves that form one
program of work:

- **Detection layer** — per-hop dashboards + data + alerting that answer "is something exposed / is anyone
  probing / did someone get in" (Envoy access logs, CrowdSec bans, Falco, nftables, external port scan).
- **Traffic-path map** — the unifying view of the ordered chain that **links into** those per-hop
  dashboards (Option A: Grafana; Option B: bespoke app).

Detection is the substance; the map is the view that makes it navigable. So: **detection first, map second**,
built incrementally.

## The vision (end state)

A single, interactive **network/security map** showing the full request path in order:

```
Internet → nftables backstop → CrowdSec (+ firewall bouncer) → Envoy Gateway (Gateway API)
         → Cilium Host Firewall → Cilium NetworkPolicy → Service/Pod
```

Clicking any hop drills into that hop's **config** (nftables ruleset, CrowdSec decisions, Gateway/HTTPRoutes,
Cilium policies) **and its live traffic** (packets/bytes, allows/drops, request rate/latency, bans).

## Why no off-the-shelf tool does this

The path crosses **four independent data planes** with no shared model or shared flow identity:

- **nftables** — netfilter in the kernel (`nft`)
- **CrowdSec** — a userspace Go daemon with its own local API/DB
- **Envoy Gateway** — an L7 proxy (Prometheus metrics + access logs + traces)
- **Cilium host firewall / NetworkPolicy** — eBPF in the kernel (observed via Hubble)

Existing tools each cover one slice: **Hubble UI** maps in-cluster flows (not host nftables/CrowdSec);
**pfSense/ntopng** map the edge (not K8s); **Grafana** shows metrics (not a clickable topology with
per-hop rule drill-down). What makes it tractable here: **the pipeline is fixed and known**, so this is a
visualization + data-aggregation problem, not a general network-mapper.

## Every hop already exposes queryable data

| Hop | Config source (rules) | Traffic/health source |
|-----|----------------------|-----------------------|
| nftables backstop | `nft -j list ruleset` (table `inet homelab_backstop`) | per-rule packet/byte/`counter` (needs `nftables_exporter` + `counter` statements) |
| CrowdSec | `cscli decisions list -o json`, parsers/scenarios | metrics `:6060` (already scraped), `cscli metrics -o json`, GeoIP (GeoLite2) |
| Envoy Gateway | `Gateway` / `HTTPRoute` CRs (kube API) | `envoy_*` Prometheus (RED per route), access logs (Loki), traces (Tempo) |
| Cilium host firewall | `CiliumClusterwideNetworkPolicy/host-firewall` | Hubble host-endpoint flows/verdicts, `hubble_*` metrics |
| Cilium NetworkPolicy | `CiliumNetworkPolicy` (per ns) | Hubble drops, `hubble_*` metrics |
| Service/Pod | Deployments/Services (kube API) | kube-state-metrics, node-exporter |

## Phased plan

### Phase 1 — simple slice (dashboards only, no new infra)

Two Grafana dashboards using data that already exists (Loki/Prometheus). Zero host/security changes, fully
Flux-managed, trivially revertible.

- **D1 — Envoy access-log detection** (`loki-stack/base/dashboards/envoy-access-logs.json`, Security folder):
  from the JSON access logs already in Loki (`{namespace="envoy-gateway-system"} | json`): request rate by
  route/path, 2xx/4xx/5xx over time, **401/403/404 spikes** (probing/unauthorized), top source IPs, top
  paths, slow routes. Answers "what paths are exposed and who is hitting them."
- **D2 — Traffic-path overview** (`loki-stack/base/dashboards/traffic-path-overview.json`, Network folder):
  a **simple** first version of the map — a Text/markdown panel laying out the ordered chain with **links**
  to each hop's detail board, plus a few existing per-hop health stats (Envoy request rate, CrowdSec `up`,
  host-firewall enforcing, Hubble drops). The nftables node is a placeholder until its exporter lands.

### Later phases (see "Deferred features")

Detection data/enrichment/alerting, then the richer live map, then optionally the bespoke app.

## Option A — Grafana-native path map — DONE (2026-07-27)

Implemented as the **Security Flow Map** (`loki-stack/base/dashboards/security-flow-map.json`, Grafana
Canvas): the edge-to-pod pipeline drawn as boxes colored by live health/severity with the key number per
hop + drill-down links, plus a service-to-service section (top talkers + intra-cluster vs edge) from Hubble
`source`/`destination` metrics. Retired the superseded overviews it replaces: `traffic-path-overview`
(the text-list placeholder for this map), `security-overview` (absorbed into the Cockpit + Falco/Trivy
boards), and the raw `envoy-proxy-global` board (kept the curated `envoy-gateway-ingress` + access-logs).
Entry points now: **Security Flow Map** (visual) + **Security & Network Cockpit** (detail). Original design
notes below.

### Original design notes

- Draw the fixed chain with Grafana **Canvas** (or **Node Graph**): each hop a node, colored live by
  throughput/health, with **data links** to that hop's detail dashboard.
- Requires the nftables exporter (below) so the nftables node shows live data.
- Show rule text via a Table/Text panel backed by Loki (periodically log `nft list ruleset` /
  `cscli decisions list`) or an Infinity datasource against a small JSON endpoint.

## Option B — bespoke "homelab netmap" app (future)

A purpose-built app: a rendered pipeline where clicking a node shows its live rules + in/out traffic.

- **Frontend**: React rendering the fixed pipeline; nodes colored by live health; click → side panel.
- **Backend/aggregator**: per-hop endpoints fetching nftables (privileged node-agent), CrowdSec (LAPI),
  Envoy/Gateway (Prometheus + kube API), Cilium (kube API + Hubble Relay).
- **Deployment**: under `kubernetes/apps/`, behind the Envoy Gateway + Dex OIDC (admin-only); read-only RBAC.

Cost/risks: real dev project (frontend + backend + node-agent + RBAC + auth); privileged host access for
nftables. Only after Option A proves the data sources and value.

## Deferred features (later phases — NOT yet implemented)

Each is a self-contained follow-on:

1. **nftables visibility** — DONE (Phase 2, 2026-07-25). Self-written stdlib-only host exporter
   (`infra/ansible/roles/nftables_exporter`, systemd, node:9630) serving named-counter metrics
   (`nftables_counter_{packets,bytes}_total{name,...}`); named `counter`s added to the `homelab_backstop`
   ruleset (incl. `c_dropped` = public traffic blocked); Prometheus `nftables` scrape job; Grafana
   "Homelab nftables backstop" dashboard (Network folder); D2 path-map nftables node now shows live
   blocked-packet rate + links to the dashboard.
2. **Real Alertmanager receiver** — currently the `null` receiver, so **nothing fires**. Add ntfy/Discord
   (needs a webhook/secret) + alert rules: unexpected open port, Falco critical, CrowdSec ban spike,
   401/403 spike, cert expiry, Flux reconcile failure.
3. **External port scan** — a CronJob (nmap/naabu) scanning the public IP from outside + alert on unexpected
   open ports (the definitive "what's exposed" check; validates the nftables backstop).
4. **CrowdSec decisions/alerts → Loki** — surface real bans (who/where/why) as logs, since these are not
   Prometheus metrics; enables a bans dashboard + GeoIP map.
5. **Threats & Origins dashboard** — DONE (2026-07-27). `loki-stack/base/dashboards/threats-origins.json`
   (Security folder, uid `homelab-threats-origins`): banned attacker IPs + live CrowdSec ban/decision log,
   top external source IPs at the gateway, top 4xx sources (probing), public scan pressure (nftables) and
   Cilium policy drops, **plus a Geomap** of origins by country. All panels are pure Loki/Prometheus (zero
   risk to the log pipeline). The map is **wired and ready** but stays empty until GeoIP enrichment is on and
   real (public) client IPs arrive — see below.
   **GeoIP enrichment — DEFERRED to public go-live (by design):**
   - *Why not now:* cluster is **tailnet-only**, so `x_forwarded_for` holds Tailscale addresses (not
     geolocatable) and CrowdSec has ~0 bans (quiet node) → the map would be empty regardless.
   - *Why it waits on the exposure decision:* how the real client IP arrives differs per path (Tailscale
     Funnel forwards it in a header / PROXY protocol; direct :443 puts it straight in XFF; Cloudflare uses
     `CF-Connecting-IP`), which changes the IP-extraction step.
   - *SAFE design (do NOT put the geoip stage on the shared promtail):* the promtail `geoip` stage opens its
     MMDB at startup — a missing/failed DB **crashloops promtail and kills ALL logging** (Falco, audit, etc.).
     Instead: (a) a monthly **CronJob** downloads the free **DB-IP** city MMDB (CC-BY, no MaxMind key) to a
     host path `/var/lib/geoip/dbip-city.mmdb`; (b) **seed + verify the file exists first**; (c) only then
     mount it read-only into promtail and enable a `match{namespace="envoy-gateway-system"}` → `json` →
     `geoip(source=<client-ip field>)` → `labels{geoip_country_code}` pipeline (low-cardinality country label).
     Two-phase + test-gate promtail health after each phase. Alternatively enrich in **CrowdSec** (isolated
     from the log pipeline; `crowdsecurity/geoip-enrich`). Geomap query is already in place:
     `sum by (geoip_country_code)(count_over_time({namespace="envoy-gateway-system", geoip_country_code=~".+"}[$__range]))`.
6. **Falco detection dashboard** — beyond the current `falco-loki.json`: shell-in-container, sensitive file
   reads, unexpected egress, with severity breakdown.
7. **Richer path map** — Grafana **Canvas/Node-Graph** with live per-hop metrics (Option A) once the
   nftables exporter + detection dashboards exist to link into.
8. **Option B app** — the bespoke interactive netmap (above).

## Related

- Enforcement tracker: [security-hardening.md](security-hardening.md)
- Host firewall layers: [../security.md](../security.md#host-firewall-layered)
- Ingress flow: [../networking.md](../networking.md)
- Observability stack: [../observability.md](../observability.md)
- Cilium/Hubble decision context: [cilium-gateway-api-findings.md](cilium-gateway-api-findings.md)
