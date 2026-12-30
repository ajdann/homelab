# Logs and dashboards

Flux manages three Helm releases in monitoring.

| Release | Purpose |
| --- | --- |
| [Alloy](alloy-host.yaml) | Tails K3s Pod log files and the host security sources listed below. Uses a read-only log mount and keeps offsets on each node. |
| [Loki](loki-release.yaml) | Runs one replica on local storage with 72-hour retention. The internal endpoint is `http://loki.monitoring.svc.cluster.local:3100`. |
| [Grafana](grafana-release.yaml) | Serves dashboards and Explore. Prometheus is the default datasource and Dex provides browser login. |

Open `https://grafana.${DOMAIN}` over the tailnet and choose Loki in Explore.
Use `{namespace="monitoring"}` for Pod logs and `{job="kubernetes-audit"}` for the K3s API audit log.
Alloy derives namespace, pod and container labels from Pod log paths. It has no Kubernetes API token.

The Grafana Helm chart generates the bootstrap admin password in the `grafana` Secret.
The [Loki and Grafana data claims](storage.yaml) use the default storage class. Keep backups outside the guest when the data matters.

## Monitoring and Alerts

### Grafana Dashboards

Flux provisions dashboards from the [dashboard files](dashboards/) through ConfigMaps.
Grafana assigns the providers and datasources in [the Grafana release](grafana-release.yaml).
### Loki network access

Loki stays on its internal service. Cilium allows Alloy and Falcosidekick to POST to the
push endpoint and Grafana to use query and Explore endpoints. The node health probes
and Loki memberlist use separate rules. Other monitoring workloads use the existing
monitoring ingress policy, which excludes Loki.

These rules restrict pod traffic. They rely on Cilium workload identity and do not provide
user authentication. Cilium trusts local host traffic by default, so treat the node and
Kubernetes administrative access as privileged. Keep the Loki service private.

During VM validation, confirm ingestion from both writers, Grafana Explore and live tail,
and readiness. Check that an unrelated monitoring pod cannot reach port 3100 and that
each writer is denied query access. Reverting the policy changes restores the previous
broader ingress.

### Hubble connection history

Cilium exports policy denials and forwarded TCP SYN observations in the original
direction. Alloy tails one file and routes the latter to `{job="hubble-forwarded"}`
with a per-node token bucket (2 records/s, burst 20). The existing
`{job="hubble-drops"}` stream bypasses that limit. Both share the exporter
file (10 MB plus two rotations), so disk pressure or a slow reader can still
lose either type. First startup skips old events.

Use the flow time, direction, endpoint IPs, workloads and ports to investigate a
time window privately. SYNs may repeat across observation points or retransmissions.
A forwarded SYN cannot establish that a handshake or request succeeded. Check the
Envoy response separately. NAT and proxies change the addresses visible to Hubble.

At 1 KiB per forwarded record the sustained budget adds about 506 MiB per node
over 72 hours before compression. Measure actual bytes against the shared 5 GiB
Loki claim, compare both streams with Hubble and check rotations and rate drops.
Revert both Cilium value files and the Alloy change together to restore denial-only export.

### Linux authentication

Alloy reads the persistent Ubuntu journal once. The Ubuntu host audit role ensures the
journal directory exists and flushes buffered entries. In Grafana Explore use
`{job="linux-auth"}` and filter by `auth_source` for OpenSSH, sudo or Tailscale SSH.
Loki receives only event categories such as accepted logins, failures, sudo command attempts
and Tailscale SSH access grants. Full messages, usernames, IPs and command arguments stay in
`journalctl` on the host. Tailscale SSH uses its own logs, and coverage currently includes
access grants. First startup reads recent history up to 15 minutes. Alloy keeps its cursor on disk.

During VM validation, check the journal is persistent and compare each source with Loki after
controlled login and sudo events. Confirm sudo command text does not appear in the Loki stream.
Revert the Alloy change to stop forwarding these events. Keep the local journal when reverting.

### Security logs

Use these selectors in Grafana Explore with the Loki datasource.

| Source | Host file or delivery path | LogQL selector |
| --- | --- | --- |
| K3s API audit | `/var/log/kubernetes/audit.log` | `{job="kubernetes-audit"}` |
| Linux access changes | `/var/log/audit/audit.log` | `{job="linux-audit"}` |
| Suricata EVE | `/var/log/suricata/eve.json` | `{job="suricata"}` |
| CrowdSec engine | `/var/log/crowdsec.log` | `{job="crowdsec"}` |
| CrowdSec bouncer | `/var/log/crowdsec-firewall-bouncer.log` | `{job="crowdsec-firewall-bouncer"}` |
| Falco alerts | HTTP via Falcosidekick at notice or higher | `{rule=~".+"}` |

Alloy tails the active host files. When it has no saved offset, it starts at the end.
For auditd, only records tagged by the homelab SSH, sudo and local identity rules go to Loki.
Full audit events and Lynis reports stay on the VM. Falco alerts use Falcosidekick as their
single delivery path to Loki, while Alloy still collects Falco's diagnostic Pod logs.

After provisioning, confirm that the expected files exist and that new records arrive in Explore.
For auditd, compare the keyed record with the full event in `ausearch`. For Falco, confirm one
alert reaches the dedicated stream. For quiet sources, verify the producer and Alloy reader
before treating a missing stream as an ingestion failure. Keep example records redacted.

To roll back, revert the configuration changes and retain Alloy's offset directory and Loki data.

#### Kubernetes / Node dashboards — CPU panels show “No data”

Prometheus homelab scrape interval is **120s** (`prometheus/base/helm-release.yaml`). `rate()` needs a window with at least two samples, so panels must use **`[5m]`** (not `$__rate_interval` / 30s). The K8s Global dashboard and Prometheus datasource `timeInterval: 120s` are configured for that.

#### Node Exporter Full — panels showing “No data”

1. **Dashboard variables (top of page):** Set **Job** to `node-exporter` and **Instance** to **All** or your node (`IP:9100`). Top gauges use a **5m** rate window so instant panels work with the 120s scrape interval.
2. **Collectors:** Configured in `prometheus/base/helm-release.yaml`: `pressure` (PSI), `processes`, `interrupts`, `tcpstat`, `systemd` (D-Bus socket mount + AppArmor `unconfined` on the `node-exporter` container). Reconcile the Prometheus HelmRelease after changing.
3. **Systemd row empty:** Check node-exporter logs for `collector failed name=systemd` / AppArmor; metrics need `node_systemd_units` in Prometheus Explore.
4. **PSI panels:** Need Linux 4.20+ with PSI (`/proc/pressure/` on the node). Enabled via `--collector.pressure` (also on by default in node_exporter).
5. **Quick checks in Grafana → Explore (Prometheus):**
   - `up{job="node-exporter"}`
   - `node_pressure_cpu_waiting_seconds_total{job="node-exporter"}`
   - `node_systemd_units{job="node-exporter",state="failed"}`
   - `node_processes_state{job="node-exporter"}`

#### Dashboards show “No data” and browser console has 401

Grafana UI loads but `/api/ds/query` returns **401** when the **OAuth session expired** (Dex access token, no refresh). Logs show `user token not found` / `No refresh token available`.

1. **Immediate:** Clear **all** site data/cookies for `grafana.${DOMAIN}` (stale `grafana_session` breaks `/api/user/auth-tokens/rotate`), then open Grafana — you should redirect to Dex only (no local login form).
2. **Dex:** Grafana static client `grafanaHomelabK8s` in `kubernetes/apps/dex/overlays/dev/dex-config.secret.enc.yaml`; scopes include `offline_access` for refresh tokens.
3. **Grafana:** `use_refresh_token`, `offline_access` scope, `server.domain`, Dex-only login (`disable_login_form`; HTTP Basic stays on for API/bootstrap).
4. **Not the cause:** Prometheus/Loki datasource URLs (401 is session auth, not datasource).

### Grafana OAuth (Dex)

Login flow: browser → `https://dex.${DOMAIN}/auth` → callback → Grafana exchanges the code at `https://dex.${DOMAIN}/token`.

Client secret: `kubernetes/infrastructure/loki-stack/overlays/dev/grafana-oidc.secret.enc.yaml` (SOPS). Must match Dex `staticClients` entry.

### Alerting

Configure alerts in Grafana:

1. Go to **Alerting** → **Alert rules**
2. Create new alert rules based on LogQL queries
3. Configure notification channels (Slack, Email, etc.)
