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

## Threat model (assume-breach)

Design target: an attacker who gets **RCE in a public-facing pod cannot** escalate or exfiltrate. Each link
in the kill-chain has a dedicated control:

| Attack step | Control that stops it |
|-------------|-----------------------|
| Container → node breakout | PSA `restricted` + Kyverno **enforce** (no privileged/hostPath/hostPID, drop caps, seccomp) |
| Steal ServiceAccount token → K8s API | `automountServiceAccountToken: false` + minimal RBAC + egress-deny to kube-apiserver from app ns |
| Lateral movement to other namespaces | per-namespace default-deny **ingress** (cross-ns denied) |
| Read secrets | RBAC-restricted secret reads + SOPS + no secrets in env |
| Exfiltrate / C2 | per-namespace default-deny **egress** everywhere |
| Initial RCE likelihood | edge auth (Dex) + WAF (CrowdSec AppSec) + rate limiting |

## Program (phased — see `.cursor/plans` / security-observability.md)

Rolled out **audit-first**, one namespace/policy at a time, **gated by the validation harness** below.

1. **Phase 1 — blast-radius containment** (before any public exposure): PSA tiering + Kyverno enforce ·
   ServiceAccount/RBAC least-privilege + apiserver egress-deny · complete egress default-deny + cross-ns ·
   secrets hygiene.
2. **Phase 2 — edge security**: Dex auth at the edge · CrowdSec AppSec WAF · Envoy rate limiting · public TLS.
3. **Phase 3 — detection & SIEM**: Alertmanager receiver + rules · K8s audit logs → Loki · CrowdSec→Loki+GeoIP
   · Falco detection dashboard · external port scan · richer path map. (Wazuh later, on a dedicated node.)
4. **Phase 4 — supply chain**: trusted registries + cosign verification + Trivy vuln gating.
5. **Phase 5 — AI workload safety**: see "AI workload security" below.
6. **Phase 6 — platform/ops**: OS/K8s CIS, backups + tested DR, HA/multi-node, incident-response runbook.

## Validation harness (safety net for every deny)

[`scripts/security-smoke-test.sh`](../../scripts/security-smoke-test.sh) — run **before and after** each
rollout (on the node, e.g. `ansible ... -m script -a scripts/security-smoke-test.sh`). Positive checks
(nodes/pods/Flux Ready, app ingress, host services, exporters) + guardrail checks (backstop default-drop,
no web ports on the public NIC, cross-namespace reach **denied**). Exits non-zero on regression; extend it
with new negative checks as each deny lands.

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

## PSA per-namespace tiering (target)

Pod Security Admission is set via namespace labels (`pod-security.kubernetes.io/{enforce,warn,audit}`).
**The control plane is out of scope** (k3s = single process; static pods bypass admission by design). Exact
levels are confirmed **audit-first** (`warn`+`audit` labels first, watch, then `enforce`). Kyverno
`PolicyException`s cover per-workload carve-outs that PSA (namespace-level only) can't express.

| Level | Namespaces | Why |
|-------|-----------|-----|
| `restricted` (enforce) | dex, homepage, headlamp, policy-reporter, reloader, cert-manager, gateway, envoy-gateway-system, blackbox-exporter, tempo, future apps + (sandboxed) AI | nonroot, drop-ALL, seccomp compatible — the real public attack surface |
| `baseline` | monitoring (promtail hostPath), prometheus (node-exporter hostPath/hostNetwork), flux-system | mild host access; can't be `restricted` cleanly |
| `privileged` / exempt | kube-system (Cilium, CoreDNS, svclb, local-path, metrics-server), falco, kured, trivy-system (node-collector), tailscale | legitimately need privileged/host access — forcing `restricted` breaks the CNI/agents |
| none | control plane | not pod-scoped on k3s / static pods bypass PSA |

## AI workload security (Phase 5)

Treat models as an **untrusted, confused deputy** — prompt injection turns the model into a proxy for
whatever it can reach or call. Controls:

- **Isolation**: dedicated namespace, `automountServiceAccountToken: false`, tight RBAC, resource quotas —
  the model pod holds **zero cluster credentials**.
- **Strict egress allowlist** (CiliumNetworkPolicy): the model reaches **only** the specific endpoints it
  needs. If injected, it cannot exfiltrate or call arbitrary URLs.
- **Sandboxed runtime**: run inference + any tool code under **gVisor or Kata** (stronger than a normal container).
- **Tool broker**: model "tools"/functions go through a least-privilege gateway with **allowlisted actions +
  its own authz** — never direct access to secrets, the API, or other services. Assume every tool it has will
  be abused.
- **I/O guardrails**: input/output prompt-injection filtering; auth + rate limiting on the endpoint.
- **Data minimization**: the model sees only what it needs; no secrets/data beyond that.

## Secret access (RBAC audit) — Phase 1.4

Read-only audit (`scripts/_secret_rbac_audit.sh` pattern) of who can read Secrets:

- **Legitimate / chart-scoped (expected):** cert-manager, cilium-operator, envoy-gateway, kyverno,
  reloader (watches secrets to roll pods), trivy-operator (scans), kube-state-metrics (metadata only,
  never values), policy-reporter, tailscale operator/proxies, and the built-in `admin/edit/view`
  aggregates + `system:*` controllers.
- **flux-operator = `cluster-admin`** (ServiceAccount `flux-system/flux-operator`): inherent to GitOps —
  it manages everything, so it is the crown-jewel identity. Mitigated: flux-system has no inbound
  (tailnet-only + Flux `networkPolicy`), egress is default-deny to `world:443` only, and the SOPS age key
  gates secret *decryption* even for cluster-admin readers of the ciphertext.
- **Fixed (least privilege):** `homepage` ClusterRole had cluster-wide `secrets get,list` — removed
  (a status dashboard on the ingress surface never needs secret values).
- **Accepted risk (documented):** `headlamp-server` can read secrets — it is a cluster **management** UI,
  so this is by design; mitigated by Dex OIDC auth + a non-cluster-admin aggregated role. Tighten via the
  chart's `clusterRoleName` if secret viewing should be denied.

## Runbook — secret rotation & break-glass

**At-rest model:** app secrets are SOPS-encrypted with **Age** (`*.secret.enc.yaml`); only ciphertext is in
git. The cluster holds the Age private key as the `sops-age` Secret in `flux-system` (used by the homelab
Kustomization's `decryption.secretRef`). That key is the **master key** — protect and back it up offline.

**Rotate an individual app secret:**
1. Update the plaintext, re-encrypt: `sops --encrypt --age <recipient> secret.yaml > overlays/dev/<app>.secret.enc.yaml` (see `docs/SOPS.md`).
2. Commit + push; Flux decrypts + applies. Reloader rolls the consuming pod (it watches the Secret).
3. Rotate the credential at the source (DB/IdP/etc.) so the old value is invalid.

**Rotate the Age master key (compromise or hygiene):**
1. Generate a new Age keypair (`age-keygen`). Keep the old key until re-encryption is complete.
2. Re-encrypt every `*.secret.enc.yaml` to the new recipient (updcsops/`sops updatekeys`), commit, push.
3. Replace the `sops-age` Secret in the cluster (out-of-band `kubectl`), reconcile Flux, verify decryption.
4. Destroy the old key material; rotate any credential that may have leaked while the old key was exposed.

**Break-glass (lost OIDC / Dex down / can't log in to apps):**
- Cluster access does **not** depend on Dex: use the direct admin kubeconfig over the tailnet
  (`secrets/kubeconfig-tailscale`, `make kubeconfig-tailscale` to regenerate). This bypasses the OIDC path.
- If the tailnet is down: recover via the provider console (SSH is still allowed on the public NIC) and
  use the node-local `/etc/rancher/k3s/k3s.yaml`.
- If a network policy locks something out: policies are reversible via `kubectl delete cnp <name> -n <ns>`
  (independent of Flux); pair with `flux suspend` before fixing git. See the flux/kube-system egress notes.
- Keep an **offline copy of the Age key** and the kubeconfig; without the Age key, encrypted secrets are
  unrecoverable.

## Public go-live checklist (run this before flipping anything to the internet)

The edge specifics are **blocked on one decision** (see the three questions below). Everything *not* tagged
`[decision]` is exposure-independent and can/should be done regardless. **Ready-to-implement specs (files,
snippets, validation) for the items below live in [build-backlog.md](build-backlog.md).**

**0. Exposure decision (pick first — everything edge-shaped depends on it):**
- [decision] **Path:** Tailscale Funnel (safest for a single VM: TLS at Tailscale's edge, no NIC ports opened,
  nftables backstop intact) · Cloudflare Tunnel (CF WAF/DDoS in front, hides origin) · direct :443 on the
  public NIC (open firewall + Let's Encrypt + public DNS A record).
- [decision] **Domain + TLS:** real domain → Let's Encrypt via cert-manager (replace the `home.lab` self-signed
  CA for public routes) · or Funnel's `*.ts.net` cert (no custom domain).
- [decision] **Auth posture:** everything behind Dex OIDC/forward-auth · mixed (some anonymous) · anonymous but
  WAF+rate-limit+headers.

**Already in place (reuse as-is):** nftables default-deny backstop · Cilium host firewall (ingress enforcing) ·
per-namespace default-deny NetworkPolicies (ingress + cross-ns) · CrowdSec detect+ban · Envoy rate limiting
(`BackendTrafficPolicy`) · Falco/Trivy/Kyverno · k3s CIS hardening + API audit log → Loki · full observability
incl. the new **Threats & Origins** board.

**Edge hardening (build once the path is chosen):**
- [ ] [decision] Terminate real TLS for public hostnames (cert-manager + Let's Encrypt, or Funnel/CF cert). No
  self-signed on public routes; HSTS on.
- [ ] [decision] Security headers at the Gateway (HSTS, X-Content-Type-Options, Referrer-Policy, frame-ancestors/CSP).
- [ ] [decision] Edge auth on sensitive routes (Dex OIDC `SecurityPolicy` / forward-auth). Default-deny routes;
  allow-list only the hostnames meant to be public.
- [ ] [decision] CrowdSec **AppSec/WAF** in front of public routes (HTTP attack rules), plus the existing bouncer.
- [ ] Tighten rate limits per public route (lower burst than internal); add per-IP limits.
- [ ] Ensure **NodePorts / kube-api / etcd / Grafana admin / Hubble** are NOT reachable publicly (confirm via the
  external port-scan CronJob below; keep them tailnet-only).

**Detection / response (do now, exposure-independent):**
- [ ] Wire a **real Alertmanager receiver** (ntfy/Discord webhook) + rules already scaffolded
  (`homelab-security-alerts`): unexpected open port, Falco critical, CrowdSec ban spike, 401/403 spike, cert
  expiry, Flux reconcile fail. (Needs a webhook secret from you.)
- [ ] **External port-scan CronJob** (nmap/naabu against the public IP from outside) → alert on unexpected open
  ports. The definitive "what's actually exposed" check; validates the nftables backstop.
- [ ] **GeoIP enrichment** for the Threats map — activate at go-live via the **safe** design in
  security-observability.md §5 (DB-IP MMDB via CronJob→hostPath→seed→verify→promtail `match` geoip stage, or
  CrowdSec-side). Extraction field depends on the chosen path (Funnel header / XFF / `CF-Connecting-IP`).

**Data safety (do now, before anything public):**
- [ ] Verify k3s **etcd/datastore snapshots** are running + **copy them off-node**; test a restore (p6-backups).
  See [runbooks/incident-response.md](../runbooks/incident-response.md).

## Change log

- 2026-07-27 — **Threats & Origins dashboard** shipped (`loki-stack/base/dashboards/threats-origins.json`,
  uid `homelab-threats-origins`): banned IPs + CrowdSec log, top source IPs, top 4xx sources, scan pressure,
  policy drops, + a geoip-ready Geomap. GeoIP enrichment deferred to public go-live with a pipeline-safe design
  (security-observability.md §5). Added the **Public go-live checklist** above; edge build blocked on the
  exposure decision (path / domain / auth all TBD by user).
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
- 2026-07-25 — nftables visibility shipped (exporter + counters + dashboard).
- 2026-07-26 — Adopted the **assume-breach program** (threat model + phased plan + PSA tiering + AI security).
  Built [`scripts/security-smoke-test.sh`](../../scripts/security-smoke-test.sh) validation harness
  (baseline: PASS=13, FAIL=0). Next: Phase 1.1 (PSA/Kyverno enforce), audit-first + harness-gated.
- 2026-07-26 — **Phase 1.1 PILOT.** PSA `enforce: restricted` on audit-clean namespaces **homepage,
  blackbox-exporter, reloader** (validated: a non-compliant pod is rejected by PodSecurity; homepage still
  rolls out; harness green). `warn`+`audit: restricted` (non-blocking) on **dex, headlamp, gateway**.
  Kyverno kept at **Audit** (flip to Enforce only after the remediation backlog below is cleared).
  **Remediation backlog for full enforce** (from live policy reports — these workloads currently FAIL
  `require-security-context`/`prevent-privileged-containers`, i.e. missing explicit hardened fields, so
  enforcing now would reject their pods): **cert-manager, envoy-gateway-system, policy-reporter, tempo,
  prometheus (non node-exporter pods), kured**. Fix each component's securityContext in its
  HelmRelease/manifest (audit-first, harness-gated), then promote its namespace to `enforce: restricted`
  and finally flip the Kyverno policies Audit -> Enforce.
- 2026-07-26 — **Phase 1.1 PSA tiering completed cluster-wide** (harness green after each): `enforce:
  restricted` on homepage/blackbox-exporter/reloader; `enforce: baseline` on cert-manager,
  envoy-gateway-system, policy-reporter, tempo, falcosidekick, dex, headlamp, gateway (reboot-safe; blocks
  breakout primitives; `warn/audit: restricted` marks the gap to restricted). Privileged/host-workload
  namespaces (prometheus, monitoring, falco, kured, trivy-system, tailscale, kube-system, flux-system)
  intentionally left exempt/privileged. Added top-level [SECURITY.md](../../SECURITY.md) (portfolio).
- 2026-07-26 — **Phase 1.2 finding**: cannot be done blanket. e.g. **homepage uses the K8s API** (cluster
  widget, has `rbac.yaml`) so `automountServiceAccountToken: false` would break it. Phase 1.2 requires
  **per-app analysis** (which apps actually call the API) + functional verification — best done attended,
  not unattended. Same for per-app egress lockdown / restricted remediation (needs exercising each app).
- 2026-07-26 — **Phase 1.1 Kyverno Audit->Enforce completed** for the 3 core security policies
  (`require-security-context`, `prevent-privileged-containers`, `podsecurity-subrule-baseline`). Made
  reboot-safe by expanding the `host-security-workloads` PolicyException to cover every current failer
  (cert-manager, envoy-gateway-system, policy-reporter, tempo, kured, prometheus) — this exception list IS
  the remediation backlog (remove per-namespace as each securityContext is hardened). Verified live: all 3
  report `Enforce`; a non-compliant pod in `default` is **rejected**; an excepted ns (cert-manager) rolls
  out cleanly (reboot-safe); harness green (13/13). Hardened `scripts/security-smoke-test.sh`: its cross-ns
  probe pod is now fully securityContext-compliant (so Kyverno admits it), and ephemeral trivy-operator
  scan/node-collector Jobs are excluded from the readiness gate (they cycle by design).
- 2026-07-26 — **Phase 1.2 (dex) done + validated**: `automountServiceAccountToken: false` on the dex
  Deployment (dex uses sqlite-on-PVC + a config Secret, no serviceAccountName, no RBAC → never calls the
  API) and promoted dex namespace to **PSA enforce restricted** (its pod spec is fully restricted-clean).
  Its `dex-egress` CiliumNetworkPolicy already allows only DNS + intra-cluster (no kube-apiserver), so the
  "apiserver egress-deny" goal is already met for dex. Harness green (13/13); dex still serves HTTP 200.
  **homepage is the counter-example**: it HAS `rbac.yaml` + a `kubernetes.yaml` widget and genuinely uses
  the API, so its SA token must stay — do NOT blanket this change.
- 2026-07-26 — **Phase 1.3 egress default-deny extended to every non-system namespace** (test-driven,
  each verified functionally). Added `CiliumNetworkPolicy` egress to **tempo, blackbox-exporter,
  cert-manager, envoy-gateway-system**. Now every app/infra namespace with pods has egress default-deny;
  only **kube-system** and **flux-system** remain open (deliberately deferred — highest blast radius:
  CNI/DNS and the GitOps self-heal loop; locking these wrong is hard to recover from and needs dedicated
  analysis). gateway has no pods.
  - **KEY CILIUM LEARNING (cost me a real regression, now documented):** in a *namespaced*
    `CiliumNetworkPolicy`, `toEndpoints: [{}]` allows **intra-namespace only** — it does NOT grant
    cross-namespace egress. My first tempo/blackbox attempt used `[{}]` and broke everything cross-ns
    (tempo remote-write to Prometheus timed out; ALL blackbox probes went `probe_success=0`). Fix =
    `toEntities: [cluster]` (all in-cluster endpoints incl. cross-ns pods/host/remote-node), which is the
    same idiom the working `prometheus-egress` already uses. The repo's other policies (falcosidekick,
    monitoring) reach cross-ns via *explicit* `toEndpoints{namespace: X}` rules — also valid. No existing
    policy is silently broken.
  - **Functional verification per component** (not just pod-Ready): blackbox `probe_success==1` for all 13
    targets (Prometheus `promtool`); tempo remote-write errors `0/120s` + `traces_*`/`tempo_*` series
    present in Prometheus; cert-manager Certificates + ClusterIssuers `READY=True`, 0 error logs;
    envoy-gateway both pods Running + all 7 end-to-end `gateway-public` probes succeed (routing intact);
    smoke harness 13/13 after each. Grafana MCP was unavailable (can't resolve the tailnet host from the
    dev box), so verification went through Prometheus `promtool` on the node instead.
- 2026-07-26 — **Phase 1.3 ingress default-deny** added for **blackbox-exporter, tempo, cert-manager**
  (each with `fromEntities: [host, remote-node, kube-apiserver]` so kubelet health probes AND the
  cert-manager admission webhook are not blocked, plus scoped per-namespace sources). Verified: all pods
  Ready; blackbox 13/13 probes succeeding; tempo scrape target `up=1`; **cert-manager webhook reachable**
  (server-side dry-run of a Certificate returned "created (server dry run)"); certs still Ready; harness
  13/13. **envoy-gateway-system ingress deliberately deferred** — it is the ingress data path (node
  tailscale-serve -> proxy, xDS, blackbox gateway probes), so its allow-set needs a careful attended audit
  before enforcing; its egress is already locked.
  - **Remaining Phase 1.3:** egress+ingress for the two system namespaces **kube-system** and
    **flux-system** (highest blast radius — CNI/DNS + GitOps self-heal loop; needs dedicated attended
    analysis), and **envoy-gateway-system ingress**. Everything else (app + infra) now has default-deny on
    both directions.
- 2026-07-27 — **flux-system egress default-deny DONE** (the self-defeating namespace — a wrong rule stops
  git sync so Flux can't pull its own fix). Applied LIVE and validated BEFORE committing.
  - **Tried Option B first (toFQDNs hostname allowlist)** — github/ghcr/`*.github.io`/`*.githubusercontent.com`/
    jetstack/cilium/tailscale/`*.docker.io`. Initial burst reconcile went green, but a gentle re-check showed
    HelmRepositories **flapping Ready↔NotReady** with `dial tcp: lookup <host>: i/o timeout`: the Cilium
    **L7 DNS proxy** that `toFQDNs` requires intermittently timed out DNS for the hourly external Helm hosts.
    Git survived (10s interval keeps it warm) but Helm chart refresh became unreliable.
  - **Fell back to Option A (chosen):** DNS (plain) + kube-apiserver + intra-ns + `toEntities: world` on
    :443 only. Re-validated: **zero** NOT-READY sources, no DNS timeouts, Flux pulled the very commit that
    adds the policy (`homelab-repo` artifact advanced), harness 13/13. Still blocks the primary risk (non-443
    exfil/C2). Lesson: for a namespace that can't tolerate DNS flapping, prefer `world:443` over `toFQDNs`.
    Policy lives in `cilium/base/flux-system-egress.yaml` (applied by the cilium Flux Kustomization, which
    reconciles before `homelab`). Recovery: `kubectl delete cnp flux-egress -n flux-system`.
- 2026-07-27 — **kube-system egress default-deny DONE** (the highest-blast-radius change — cluster DNS).
  Key insight from probing first: the CNI/control-plane pods (cilium, cilium-operator, cilium-envoy,
  metrics-server) run **hostNetwork** → they carry the `host` identity and are **not** selected by a
  namespaced CNP, so this policy can't break them. It governs only CoreDNS, hubble-relay/ui,
  local-path-provisioner, svclb. CoreDNS does `forward . /etc/resolv.conf` to external upstreams, so the
  policy allows `cluster` + `kube-apiserver` + **`world:53` (UDP/TCP)** and denies all other external egress.
  Applied LIVE with an immediate external-DNS check: CoreDNS 0 errors, GitRepository resolved github.com and
  advanced its revision, all Helm sources Ready, all selected pods Running. (A one-off harness FAIL right
  after apply was Flux catching kyverno-operator/cilium **mid-reconcile** — `Ready=Unknown, Healthy=True` —
  not a real failure; settled to green.) Policy: `cilium/base/kube-system-egress.yaml`. Recovery:
  `kubectl delete cnp kube-system-egress -n kube-system`.
  - **egress default-deny is now on EVERY namespace with pods.** Remaining Phase 1.3 gaps are ingress-only
    on the two "meant-to-be-broadly-reachable" namespaces: `envoy-gateway-system` (the ingress point; many
    OIDC clients + host tailscale-serve legitimately reach it) and `kube-system` (CoreDNS must be reachable
    by every pod). Both are **low security value + high risk of missing a legitimate source**, so they are
    intentionally left ingress-open. flux-system ingress is already default-denied by Flux's own
    `networkPolicy: true` policies.
- 2026-07-26 — **Phase 1.4 secrets-hygiene audit (read-only)**:
  - ✅ **No hardcoded credentials** in any active workload: every sensitive env var uses `secretKeyRef`
    (e.g. Wazuh `INDEXER_USERNAME/PASSWORD`, pocket-id `STATIC_API_KEY`); the literal `value:` fields are
    all non-secret (URLs, file paths, `HOMEPAGE_ALLOWED_HOSTS='*'`, JVM opts).
  - ✅ **Active app secrets are SOPS-encrypted** (`*.secret.enc.yaml`): dex-config, grafana-oidc,
    headlamp-oidc, policy-reporter-oidc.
  - ✅ The `gateway/base/gateway.yaml` "Secret" is only a TLS `certificateRefs` pointer to the
    cert-manager-provisioned `home-lab-tls` (not a stored secret).
  - ⚠️ **Finding (not deployed, low risk):** disabled/superseded apps (authentik, wazuh, gitea, nextcloud,
    seafile, pocket-id) ship plaintext `*.secret.yaml` files with **placeholder** creds
    ("ThisIsNotASecurePassword"). They are commented out of every overlay so nothing is live, but the
    convention is inconsistent (a footgun if an app is enabled as-is). **Recommendation (attended):** before
    enabling any of these, convert to `*.secret.enc.yaml` (SOPS) or delete the dead trees (all superseded by
    Dex). Left as-is now to avoid destructive/out-of-scope changes.
  - **Deferred (attended, cluster-RBAC):** enumerate ClusterRoles/Roles granting `secrets get/list/watch`
    and trim to least privilege; document a rotation + break-glass procedure. These change live RBAC and
    should be done with eyes on the cluster.
- 2026-07-27 — **Phase 1.2 SA-token drop for API-less infra**: `automountServiceAccountToken: false` on
  tempo, blackbox-exporter, falcosidekick via Flux `postRenderers` (charts expose no toggle). Verified
  automount=false + still functional (tempo `up=1`, 13 probes OK, falcosidekick listening→Loki). API-using
  infra (cert-manager, reloader, kured, trivy, falco, prometheus, policy-reporter, headlamp, kyverno,
  envoy-gateway) intentionally keep tokens.
- 2026-07-27 — **Phase 3 alert rules** (`homelab-security-alerts` PrometheusRule): backstop integrity
  (`HostFirewallBackstopMissing`), public drop-spike, CrowdSec engine-down + scenario-triggered, blackbox
  probe-failed + cert-expiry. Loaded + evaluating; fires to the Alertmanager UI (null receiver — external
  delivery still deferred). Complements the kube-prometheus default rules.
- 2026-07-27 — **Ingress default-deny now on 100% of namespaces**: added kube-system + envoy-gateway-system
  ingress (necessarily cluster+host-permissive — CoreDNS/ingress must be broadly reachable; value = explicit
  default-deny posture + denying non-cluster ingress). Validated live: git Ready (DNS intact), 7/7
  gateway-public probes (envoy path intact), no pods disrupted.
- 2026-07-27 — **Phase 1.4 completed**: RBAC secret-read audit (above) + removed homepage's cluster-wide
  secret read + added the secret rotation / break-glass runbook. Phase 1 (blast-radius containment) is now
  functionally complete.
- 2026-07-27 — **Phase 3 detection status.** Already wired (verified): Falco→Loki + Falco dashboard,
  Envoy access-logs→Loki + dashboard, CrowdSec metrics + dashboard, blackbox probes, nftables backstop
  dashboard, and the new `homelab-security-alerts` PrometheusRule. **Three detection items deferred with
  ready-to-apply plans** (each needs a watched op or external infra — they are visibility, not access
  control, which is done):
  - **CrowdSec decisions → Loki (+GeoIP):** CrowdSec logs to **journald** (no `/var/log/*.log`), so add a
    promtail `journal` scrape (mount `/var/log/journal` + a `journal` scrape_config filtering
    `_SYSTEMD_UNIT=crowdsec.service`/`crowdsec-firewall-bouncer.service`) in the loki-stack promtail values,
    **or** set CrowdSec `common.log_media: file` (crowdsec role) to write a file promtail already sees under
    `/var/log`. GeoIP = promtail `geoip` stage + a MaxMind GeoLite2 DB (needs a free license key). Verify
    promtail stays Running (a bad snippet crashloops the log pipeline) then query `{job="crowdsec"}`.
  - **K8s API audit logs → Loki (CIS):** add an audit policy file to the `k3s_server` role + apiserver args
    `--audit-policy-file` + `--audit-log-path=/var/log/kubernetes/audit.log` (+ rotation) in
    `k3s-config.yaml.j2`; the policy file MUST exist before k3s starts (order the tasks) or the apiserver
    won't boot. This **restarts k3s (control-plane blip)** — do it watched, validate the policy, confirm
    `kubectl` recovers, then add a promtail scrape for `/var/log/kubernetes/audit.log`. Recovery: remove the
    audit args + restart via SSH/provider console.
  - **External port scan:** true external-perspective scanning needs an **off-cluster vantage** (2nd
    VPS/SaaS/GitHub-Action nmap against the public IP); an in-cluster CronJob hits hairpin NAT and is
    low-fidelity. Meanwhile backstop integrity is covered by the `HostFirewallBackstopMissing` alert + the
    harness "no web/API ports on public NIC" check.
- 2026-07-27 — **Phase 1.2 + ingress completion + detection alerts landed** (this batch): SA-token drop for
  API-less infra (postRenderers), `homelab-security-alerts` PrometheusRule, ingress default-deny on the
  last two namespaces (kube-system + envoy-gateway-system → default-deny on 100% of namespaces), homepage
  secret-RBAC removal, and the rotation/break-glass runbook. Harness green (13/13) throughout.
- 2026-07-27 — **Phase 2/3/4/6 batch (all verified, harness 13/13):**
  - **Phase 4 (supply chain):** `restrict-image-registries` Kyverno policy (Audit) — trusted-registry
    allow-list. (`prevent-latest-tag` + `verify-flux-images` cosign already existed.) NOTE: functional
    cosign `verifyImages` for workloads needs Kyverno→sigstore egress (`kyverno-egress` is DNS+apiserver+
    intra-ns only) — a deliberate `world:443` tradeoff, deferred.
  - **Phase 2 (edge):** local rate-limit `BackendTrafficPolicy` on the Gateway (Accepted=True; 200 req/s
    flood backstop). **Edge OIDC (SecurityPolicy) evaluated, deferred:** apps already do their own Dex OIDC;
    the real gain is auth on the currently-unauthenticated `hubble` + `alertmanager` routes — add a Dex
    staticClient + `SecurityPolicy` on those two HTTPRoutes (risky OIDC flow; do watched).
  - **Phase 3 (detection):** external port-scan **GitHub Action** (off-cluster nmap vantage; fails on
    unexpected open ports; set `HOMELAB_PUBLIC_IP` secret to enable). **K8s API audit log → Loki** and
    **CrowdSec decisions → Loki** now working (verified: 9943 audit lines + `crowdsec`/`crowdsec-firewall-
    bouncer` job labels in Loki). Gotcha fixed: loki-stack promtail only mounts `/var/log/pods`, so mounted
    host `/var/log` at `/var/log/host`; CrowdSec switched to file logging (`common.log_media: file`).
  - **Phase 6 (platform/CIS):** **k3s API audit logging + secrets-encryption at rest** via a
    `config.yaml.d` drop-in (codified in the `k3s_server` role; applied live with a WATCHED apiserver
    restart + auto-rollback — recovered clean, encryption `Enabled`, audit.log writing). etcd snapshots
    confirmed running by default (every 12h, retain 5). Added the **incident-response + backup/DR runbook**
    ([../runbooks/incident-response.md](../runbooks/incident-response.md)). Remaining Phase 6: off-node
    snapshot copies (needs S3/remote) + PVC backup.
- 2026-07-27 — **Phase 6/CIS: `protect-kernel-defaults` enabled** (kubelet fail-closes instead of silently
  overwriting kernel sysctls). Set the six kubelet-expected sysctls first (`/etc/sysctl.d/90-kubelet-cis.conf`
  via the `k3s_server` host-sysctl task: vm.overcommit_memory=1, vm.panic_on_oom=0, kernel.panic=10,
  kernel.panic_on_oops=1, kernel.keys.root_maxkeys/maxbytes), then added `protect-kernel-defaults: true` to
  the k3s hardening drop-in. Applied live with a WATCHED restart + auto-rollback — kubelet/apiserver came
  back clean (node Ready), harness 13/13. Codified in the role (IaC).
