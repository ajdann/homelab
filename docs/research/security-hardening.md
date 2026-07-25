# Security & network hardening tracker

Living checklist for tightening this homelab, especially ahead of **exposing services publicly** and
**onboarding other users**. This is the "what's done / in progress / planned" companion to
[security.md](../security.md) (which describes what *is* deployed) and [networking.md](../networking.md).

Update this doc as items land. Keep the change log at the bottom dated.

Status: `[x]` done · `[~]` in progress · `[ ]` planned

## Goals

- Today: **tailnet-only** access; no unauthenticated public exposure.
- Soon: expose **selected** services to the internet + let **other users** in.
- Non-negotiables: know **what is exposed**, **detect unauthorized access**, and **enforce least-privilege**
  at every layer — with alerts that actually fire.

## Next up (agreed priorities — deferred, to do later)

Decided 2026-07-12 to defer these and do them **gradually/properly** later:

1. **Detection layer** — external port scan, Envoy access-log dashboard (401/403/404 + GeoIP), and real
   Alertmanager notifications (see §2 + §4).
2. **Extend workload egress default-deny** to the remaining namespaces — done gradually, one namespace at a
   time, via a per-namespace **egress audit** (observe with Hubble → build allow-set → enforce). See the
   "workload egress lockdown" runbook below.

Host egress stays open (see egress analysis). These are the next work items when we return to hardening.

## Mental model (important)

The security tools are **not one linear chain** — they act at different layers and on two different paths.
See [networking.md](../networking.md) and [security.md](../security.md#host-firewall-layered).

- **Host / public-edge path** (SSH, direct-to-public-IP): `eth0` → nftables `homelab_backstop` (drop
  non-allowed public) → nftables `crowdsec` bouncer (drop banned IPs) → Cilium Host Firewall (eBPF, **enforcing ingress**).
- **App ingress path** (your services): `tailscale0` → `tailscale serve :443` → Envoy Gateway (TLS/routing)
  → Cilium NetworkPolicy → Service/Pod. **This path currently bypasses the nftables backstop and CrowdSec.**
- **CrowdSec is detection-driven, not inline** — it analyzes logs and bans via the bouncer's nftables table.
  It only sees **host logs (SSH)** today; app requests are not covered until Envoy logs are fed to it.

## 1. Edge & host firewall

- [x] nftables backstop — default-deny on the public NIC (`infra/ansible/roles/host_firewall`)
- [x] Cilium Host Firewall enabled (`hostFirewall.enabled`) + host CCNP shipped **non-enforcing**
      (`kubernetes/infrastructure/cilium/base/host-firewall-ccnp.yaml`)
- [x] Host FW: **enforcing ingress default-deny** — validated via PolicyAuditMode 2026-07-12 (0 would-deny;
      the nftables backstop covers the world side, app ingress is host-local). Egress left open. (runbook below)
- [x] nftables `counter` statements + `nftables_exporter` (host exporter node:9630) + Grafana "nftables
      backstop" dashboard; live blocked-packet rate on the traffic-path map (2026-07-25)
- [ ] Decide: dynamic tailnet-only SSH close (drop public `22` once inventory is on the tailnet)

## 2. Detection & visibility

- [x] CrowdSec engine + nftables bouncer (host/SSH) — `infra/ansible/roles/crowdsec`
- [x] CrowdSec Grafana dashboard rebuilt on real `cs_*` metrics (Security folder)
- [ ] CrowdSec **decisions/alerts → Loki** (real "who was banned, from where, why" view)
- [ ] Cover **app traffic**: feed Envoy access logs to CrowdSec **or** add CrowdSec **AppSec/WAF**
- [ ] **Envoy access-log detection** dashboard: 4xx/401/403/404 spikes, top paths, top source IPs, GeoIP
- [ ] **External port scan** (nmap/naabu CronJob against the public IP) + alert on unexpected open ports
- [ ] **Falco detection** dashboard + alerts (shell-in-container, sensitive file reads, unexpected egress)
- [ ] **Option A** edge-to-pod traffic-path map — see [security-observability.md](security-observability.md)

## 3. Access control (before going public / multi-user)

- [ ] **Authentication at the edge** — Dex OIDC via Envoy Gateway `SecurityPolicy` (no unauthenticated exposure)
- [ ] **Rate limiting** — Envoy Gateway `BackendTrafficPolicy`
- [ ] **Dex login audit** → Loki (who authenticated, failures)
- [ ] Review **Tailscale ACLs** + per-user grants for shared access
- [ ] Per-service exposure decision: which services go public vs stay tailnet-only

## 4. Alerting (currently NOT wired)

- [ ] Alertmanager real receiver (ntfy/Discord/etc.) — currently the `null` receiver, **nothing fires**
- [ ] Alerts: unexpected open port · Falco critical · CrowdSec ban spike · 401/403 spike · cert expiry ·
      node/Flux reconcile failures

## 5. Policy & posture (phased tightening)

- [x] Kyverno policies (Audit mode) + Policy Reporter UI
- [x] Trivy Operator (config/RBAC/infra + CIS/NSA/PSS compliance)
- [x] Cilium `CiliumNetworkPolicy` per namespace — default-deny **ingress** (co-located with each component)
- [x] Cilium `CiliumNetworkPolicy` per namespace — default-deny **egress** for app/security namespaces
      (allow DNS + kube-apiserver + cluster/host/remote-node, **no internet**): dex, homepage, prometheus,
      monitoring, falco, falcosidekick, trivy-system, kyverno, kured, reloader, policy-reporter, headlamp
- [ ] Extend egress default-deny to remaining namespaces (kube-system, flux-system, cert-manager, gateway,
      envoy-gateway-system, tempo) — several legitimately need external egress (Flux→GitHub, OTLP); do carefully
- [ ] Kyverno: move key policies Audit → Enforce (phased)
- [ ] (Optional, HIGH-RISK) host egress default-deny — see "Egress lockdown" note below

## Egress lockdown (host vs workload) — analysis

There are **two** kinds of egress control; they are very different in value and risk.

- **Workload/pod egress (recommended, mostly DONE):** per-namespace `CiliumNetworkPolicy` with
  `endpointSelector: {}` and an `egress` allow-list (DNS + kube-apiserver + cluster/host/remote-node). This
  is default-deny egress for pods — a compromised app in those namespaces **cannot phone home**. Already
  applied to the app/security namespaces (see checklist). Extending it to the remaining namespaces is the
  right next step, done carefully (Flux/source-controller needs GitHub; tempo may receive OTLP; etc.).
- **Host egress (node's own outbound) — NOT recommended:** setting `enableDefaultDeny.egress: true` on the
  Cilium Host Firewall CCNP would default-deny the **node's** outbound. The node must reach a long,
  changing list: kube-apiserver, **Tailscale DERP relays**, **container registries** (image pulls), DNS,
  NTP, apt security updates, **GitHub** (Flux), CrowdSec CTI/hub, etc. Allow-listing all of that on a
  single node is fragile and high-lockout-risk for little real gain (the node is already tailnet-only
  inbound + nftables-guarded). Recommendation: **keep host egress open**; invest in workload egress instead.
  If host egress control is ever wanted, do it as a **targeted** block (specific bad destinations), not a
  default-deny — and only via the same audit-first method as the ingress runbook.

## Runbook — Cilium Host Firewall: audit → enforce (ingress)

Goal: enforce host ingress default-deny **without** locking out SSH or breaking app ingress. Do NOT
just flip `enableDefaultDeny.ingress: true` on the current minimal allow-set — the NodePort/Envoy path,
ICMP, etc. are not yet allowed and would be dropped.

Prereqs: **Contabo VNC console** open (out-of-band recovery — a wrong host policy blocks SSH even though
nftables allows `22`, because a packet must pass *both* netfilter and the eBPF host policy).

1. **Expand the allow-set** in `host-firewall-ccnp.yaml` with the expected host ingress:
   NodePort range `30000-32767` (tcp/udp), `:80`/`:443` if ServiceLB binds them, ICMP + ICMPv6,
   kube-apiserver `6443`, plus the existing SSH `22` / Tailscale `41641` / cluster/health entities.
2. **Enable PolicyAuditMode on the host endpoint** (runtime — audits instead of drops):
   ```bash
   HEP=$(k3s kubectl -n kube-system exec ds/cilium -- cilium endpoint list -o json \
     | jq '.[] | select(.status.identity.id==1) | .id')
   k3s kubectl -n kube-system exec ds/cilium -- cilium endpoint config "$HEP" PolicyAuditMode=Enabled
   ```
   Caveat: audit mode is **runtime + per-endpoint** and resets if cilium-agent restarts (which would then
   ENFORCE). Treat it as a temporary observation window, not a permanent state.
3. **Set `enableDefaultDeny.ingress: true`** in the CCNP, commit/push (Flux applies). With audit on, denies
   are logged as AUDIT, not dropped.
4. **Observe** real traffic for a while (SSH, an app request via the tailnet, kubectl, a kured reboot window):
   ```bash
   k3s kubectl -n kube-system exec ds/cilium -- hubble observe --identity 1 --verdict AUDIT --last 200
   k3s kubectl -n kube-system exec ds/cilium -- cilium monitor -t policy-verdict | grep -i audit
   ```
5. **Add every legitimate AUDIT-denied flow** to the allow-set; repeat until AUDIT is quiet.
6. **Enforce**: disable audit mode (`PolicyAuditMode=Disabled`) with the VNC console open; verify SSH + app
   ingress still work. Keep **`egress: false`** (host egress lockdown is high-risk and low-value here).
7. If anything breaks: revert `enableDefaultDeny.ingress: false` (push) or fix via VNC console.

Scope: **ingress only**. Leave egress non-enforcing.

## Runbook — workload egress lockdown (gradual, per namespace)

For each remaining namespace, **audit before enforce** (same philosophy as the host ingress runbook):

1. **Observe** what the namespace actually talks to (run for a representative period):
   ```bash
   k3s kubectl -n kube-system exec ds/cilium -- hubble observe --namespace <ns> \
     --traffic-direction egress --last 500 -o compact
   ```
2. **Draft** a `CiliumNetworkPolicy` (`endpointSelector: {}`, `egress:`) allowing only what showed up: DNS
   (kube-dns `:53`), kube-apiserver, required in-cluster peers, and any **genuinely needed external**
   destinations (Flux source-controller → GitHub, registries). Prefer FQDN/CIDR rules for externals.
3. **Roll out one namespace at a time**, lowest-risk first; watch drops after applying:
   ```bash
   k3s kubectl -n kube-system exec ds/cilium -- hubble observe --namespace <ns> --verdict DROPPED --last 200
   ```
4. Add any missed legitimate peer, then move to the next namespace. Do **not** batch all namespaces at once.

Namespaces still open (need external egress — handle last / carefully): `flux-system` (GitHub),
`cert-manager`, `gateway` / `envoy-gateway-system`, `tempo`, `kube-system`.

## Change log

- 2026-07-12 — Created tracker. Done so far: nftables backstop, CrowdSec (engine+bouncer+dashboard),
  Cilium Host Firewall enabled (non-enforcing), per-component network policies, Gateway API CRD/bootstrap
  fixes.
- 2026-07-12 — **Cilium Host Firewall now ENFORCING ingress default-deny.** Ran the audit runbook
  (fail-safe: Flux suspended, live-patched enforce + PolicyAuditMode) → **0 would-deny verdicts** →
  committed `enableDefaultDeny.ingress: true`, unsuspended Flux, disabled audit. Verified: fresh SSH,
  `dex` ingress 200, node Ready, no host drops. Egress remains non-enforcing.
  Next: detection layer (external port scan, Envoy access-log dashboard, real alerting), then Option A map.
- 2026-07-12 — Deferred by decision: (1) detection layer (§2/§4) and (2) extending workload egress
  default-deny (§5). To be done gradually later via per-namespace egress audit (see workload-egress runbook).
  Host egress stays open.
