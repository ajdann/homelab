# Build backlog — ready-to-implement specs

Concrete, buildable specs for the security/observability work that is **deferred but planned**. Each item is
self-contained: **goal, prerequisites, files to touch, steps (with snippets), validation, and effort/risk** —
enough to implement in one sitting later.

Companion to:
- [security-hardening.md](security-hardening.md) — the phased tracker + public go-live checklist.
- [security-observability.md](security-observability.md) — the visibility/detection epic.
- [../runbooks/incident-response.md](../runbooks/incident-response.md) — IR + DR procedures.

Status legend: `[decision]` = blocked on the exposure decision (path / domain / auth). Everything else is
**exposure-independent** — safe to build now, before publishing.

---

## 1. k3s datastore backup (off-node) + restore test — exposure-independent, do first

**Goal:** survive node loss / bad upgrade. Recover the whole cluster state (etcd) to a new VM.

**Facts about this cluster (verified):**
- k3s runs with `--cluster-init` → **embedded etcd** (not SQLite). So k3s's built-in **etcd-snapshot** applies.
  Default: auto-snapshot every 12h, retain 5, in `/var/lib/rancher/k3s/server/db/snapshots/`.
- **Secrets are encrypted at rest** (`secrets-encrypt` enabled, see
  `infra/ansible/roles/k3s_server/files/config.d-hardening.yaml`). ⚠️ A snapshot is **useless without the
  encryption key** — `/var/lib/rancher/k3s/server/cred/encryption-config.json` must be backed up **separately
  and offsite**, or a restore cannot decrypt Secrets.

**Prereqs:** an off-node destination (S3/B2/MinIO bucket, or a remote host over SSH).

**Steps:**
1. **Confirm snapshots exist** (already on by default):
   ```bash
   ls -lh /var/lib/rancher/k3s/server/db/snapshots/
   sudo k3s etcd-snapshot save   # take one on demand
   ```
2. **Tune schedule/retention** — add to k3s config (Ansible: extend `k3s-config.yaml.j2` or a `config.d` drop-in):
   ```yaml
   etcd-snapshot-schedule-cron: "0 */6 * * *"   # every 6h
   etcd-snapshot-retention: 10
   ```
3. **Off-node — pick one:**
   - **Native S3** (simplest, k3s does the upload). Add to k3s config + a SOPS secret for creds:
     ```yaml
     etcd-s3: true
     etcd-s3-endpoint: "s3.example.com"
     etcd-s3-bucket: "homelab-etcd"
     etcd-s3-folder: "contabo"
     # etcd-s3-access-key / secret-key via env or config (keep in secrets/, SOPS)
     ```
   - **Or a systemd timer** on the node that `rsync`/`rclone`s the snapshots dir **+** the encryption-config to
     a remote target (new tiny Ansible role `etcd_backup`, mirrors the `nftables_exporter` role layout).
4. **Also back up offsite (once, and on rotation):** `encryption-config.json`, the node token
   (`/var/lib/rancher/k3s/server/token`), and `secrets/` (SOPS age key lives outside the cluster).
5. **Restore test** (do it once so it's proven — on a throwaway VM):
   ```bash
   # stop k3s, then:
   k3s server --cluster-reset \
     --cluster-reset-restore-path=/path/to/snapshot-file
   # restore encryption-config.json to the same path BEFORE starting if Secrets are encrypted
   ```

**Validation:** snapshot file present off-node; restore on a scratch VM brings the cluster up and Secrets decrypt
(`kubectl get secret -A` + read one value). Document the restore in the IR runbook.

**Effort:** S (S3 path) – M (systemd/rsync role + restore drill). **Risk:** low (read-only backup; restore only tested on scratch VM).

---

## 2. External port-scan CronJob — exposure-independent, high value before publishing

**Goal:** the definitive "what is actually reachable from the internet" check; validates the nftables backstop and
catches accidental exposure (NodePorts, kube-api, Grafana, Hubble). This is *outside-in*, unlike internal policy.

**Design:** a CronJob that scans the node's **public IP** and compares open ports to an allow-list
(22/SSH, 41641/Tailscale, plus whatever is intentionally public later). Deviations → log line → Loki → alert.

**Prereq for accuracy:** to scan from *outside* the node's own network view, run the scan from a **different
network** if possible (e.g. a small external runner / GitHub Actions on a schedule hitting the public IP).
A pod on the node still detects most misconfigs but sees the node from inside. Note this limitation in the doc.

**Files:** `kubernetes/infrastructure/port-scan/base/{cronjob.yaml,configmap-allowlist.yaml,kustomization.yaml}` +
overlays/dev; enable in `infrastructure/overlays/dev/kustomization.yaml`.

**CronJob sketch** (naabu or nmap; runs `restricted`-compliant, non-root, read-only fs):
```yaml
apiVersion: batch/v1
kind: CronJob
metadata: { name: external-port-scan, namespace: port-scan }
spec:
  schedule: "17 */6 * * *"
  jobTemplate:
    spec:
      template:
        spec:
          restartPolicy: Never
          securityContext: { runAsNonRoot: true, runAsUser: 1000, seccompProfile: { type: RuntimeDefault } }
          containers:
            - name: scan
              image: instrumentisto/nmap:latest   # pin a digest
              securityContext: { allowPrivilegeEscalation: false, capabilities: { drop: [ALL] }, readOnlyRootFilesystem: true }
              command: ["/bin/sh","-c"]
              args:
                - |
                  IP="$PUBLIC_IP"
                  nmap -Pn -T4 --top-ports 1000 -oG - "$IP" \
                    | awk '/Ports:/{print}' \
                    | tr ',' '\n' | grep -oE '[0-9]+/open' \
                    | sed 's#/open##' | sort -n > /tmp/open
                  # allow-list from mounted configmap /config/allowed (one port per line)
                  UNEXPECTED=$(comm -23 /tmp/open <(sort -n /config/allowed))
                  if [ -n "$UNEXPECTED" ]; then
                    echo "PORTSCAN_ALERT unexpected_open_ports=$(echo $UNEXPECTED | tr '\n' ' ')"
                    exit 0   # log-only; alerting via Loki rule
                  fi
                  echo "PORTSCAN_OK open=$(cat /tmp/open | tr '\n' ' ')"
              env: [ { name: PUBLIC_IP, value: "REPLACE_OR_FROM_CONFIGMAP" } ]
              volumeMounts: [ { name: allow, mountPath: /config } ]
          volumes: [ { name: allow, configMap: { name: portscan-allowlist } } ]
```

**Alerting:** Loki alert rule (Grafana or a `LokiRule`) on `PORTSCAN_ALERT`, once §3 has a receiver. Also surface
the last result on the **Threats & Origins** or **Security Cockpit** dashboard.

**Validation:** run the Job manually; with only 22/41641 public it logs `PORTSCAN_OK`; temporarily allow a test
port and confirm `PORTSCAN_ALERT`.

**Effort:** M. **Risk:** low (read-only scan of own IP; log-only).

---

## 3. Alertmanager receiver (make alerts actually fire) — exposure-independent, needs a webhook from you

**Goal:** the `homelab-security-alerts` PrometheusRule already exists but the receiver is `null` → **nothing
fires**. Wire a real receiver so bans, Falco criticals, 401/403 spikes, cert expiry, and Flux failures notify you.

**Prereq (only human input needed):** a webhook — **ntfy** (self-hostable / free) or Discord/Slack incoming webhook.

**Files:** Alertmanager config lives with the kube-prometheus-stack HelmRelease
(`kubernetes/infrastructure/prometheus/base/helm-release.yaml`, `alertmanager.config`). Webhook URL → a SOPS
secret (`overlays/dev/*.secret.enc.yaml`) referenced by Alertmanager.

**Config sketch (ntfy example):**
```yaml
alertmanager:
  config:
    route:
      receiver: ntfy
      group_by: ['alertname','namespace']
      routes:
        - matchers: ['severity="critical"']
          receiver: ntfy
          repeat_interval: 1h
    receivers:
      - name: ntfy
        webhook_configs:
          - url: "https://ntfy.sh/REPLACE-secret-topic"   # or from secret via env
            send_resolved: true
```
Discord: use `discord_configs` (native in recent Alertmanager) or a webhook bridge.

**Steps:** add receiver + route → put the URL/topic in a SOPS secret → confirm existing rules route by
`severity`. Optionally add rules for: unexpected open port (from §2), CrowdSec ban spike, 401/403 spike.

**Validation:** `amtool` or trigger a test alert (e.g. temporarily lower a threshold) → notification arrives;
`send_resolved` clears it.

**Effort:** S. **Risk:** low.

---

## 4. GeoIP enrichment (populate the Threats world map) — activate at public go-live

The **Threats & Origins** dashboard + Geomap panel are **already built**
(`kubernetes/infrastructure/loki-stack/base/dashboards/threats-origins.json`). Only the enrichment (the
`geoip_country_code` label) is missing, and it should be turned on when real public client IPs exist.

**⚠️ Safety rule:** do **not** add the `geoip` stage to the shared promtail DaemonSet — the stage opens its MMDB
at startup and a missing/failed DB **crashloops promtail and drops ALL logging** (Falco, audit, everything).

**Safe design (two-phase, test-gated):**
1. **Seed the DB out-of-band.** A monthly CronJob downloads the free **DB-IP** city MMDB (CC-BY, no MaxMind key)
   to a **host path** and verifies it:
   ```sh
   M=$(date +%Y-%m)
   wget -qO /tmp/db.gz "https://download.db-ip.com/free/dbip-city-lite-$M.mmdb.gz" \
     && gunzip -f /tmp/db.gz && mv /tmp/db /var/lib/geoip/dbip-city.mmdb
   ```
   (Ansible `geoip_db` role or a k8s CronJob with a hostPath mount. Egress to `download.db-ip.com:443` allowed by
   the monitoring egress policy.)
2. **Only after the file exists**, mount it read-only into promtail and enable a scoped stage
   (`config.snippets.pipelineStages` in `loki-stack/base/helm-release.yaml`):
   ```yaml
   - match:
       selector: '{namespace="envoy-gateway-system"}'
       stages:
         - json: { expressions: { client_ip: <FIELD> } }   # FIELD depends on exposure path (below)
         - geoip: { db: /geoip/dbip-city.mmdb, db_type: city, source: client_ip }
         - labels: { geoip_country_code: }                  # low-cardinality label, safe
   ```
   Mount the hostPath `/var/lib/geoip` at `/geoip` (readOnly) via `extraVolumes`/`extraVolumeMounts`.
3. **Test-gate:** after enabling, verify `promtail` pods are `Running`/`Ready` and logs show no geoip errors
   **before** trusting it. If it flaps, revert the stage (dashboard degrades gracefully to empty map).

**Which field is `<FIELD>`?** `[decision]` depends on the path:
- Tailscale Funnel → real client IP arrives via a Funnel header / PROXY protocol (map that into an access-log field).
- Direct :443 → `x_forwarded_for`.
- Cloudflare Tunnel → `CF-Connecting-IP`.

**Alternative (fully isolated from the log pipeline):** enrich in **CrowdSec** with `crowdsecurity/geoip-enrich`
(host-side) and surface country from CrowdSec logs — no promtail risk at all.

**Validation:** `sum by (geoip_country_code)(count_over_time({namespace="envoy-gateway-system",
geoip_country_code=~".+"}[$__range]))` returns rows → the Geomap fills in.

**Effort:** M. **Risk:** medium (mitigated by two-phase seed + test-gate + graceful-empty fallback).

---

## 5. Edge hardening (public exposure) — `[decision]` all blocked on path / domain / auth

Build after the exposure model is chosen. Summary here; details will firm up once the path is picked.

- **Real TLS** — cert-manager + Let's Encrypt `ClusterIssuer` (HTTP-01 or DNS-01) for public hostnames; replace
  the `home.lab` self-signed CA on public routes only. Or use Funnel/Cloudflare edge certs.
- **Security headers** — HSTS, `X-Content-Type-Options`, `Referrer-Policy`, `frame-ancestors`/CSP via an Envoy
  Gateway `SecurityPolicy` / response-header filter on public routes.
- **Edge auth** — Dex OIDC `SecurityPolicy` (or forward-auth) on sensitive routes; default-deny, allow-list only
  intentionally-public hostnames. (Existing pending item `p2-edge-auth`.)
- **WAF** — CrowdSec **AppSec** component in front of public routes (HTTP attack rules) on top of the bouncer.
- **Per-route rate limits** — tighten the existing `BackendTrafficPolicy` for public routes (lower burst, per-IP).
- **Confirm nothing sensitive is public** — kube-api / etcd / NodePorts / Grafana admin / Hubble stay
  tailnet-only; verify with §2.

---

## Suggested order

1. **§1 backups** (before anything public — data safety).
2. **§3 alerting** (so §2/detection can actually notify) — needs your webhook.
3. **§2 external port-scan** (know what's exposed).
4. Choose exposure path → **§5 edge hardening** → **§4 GeoIP** (turns the world map on with real data).
