# Logs and dashboards

Flux manages three Helm releases in monitoring.

| Release | Purpose |
| --- | --- |
| [Alloy](alloy-host.yaml) | Tails K3s Pod log files and four host security sources. Uses a read-only log mount and keeps offsets on each node. |
| [Loki](loki-release.yaml) | Runs one replica on local storage with 72-hour retention. The internal endpoint is `http://loki.monitoring.svc.cluster.local:3100`. |
| [Grafana](grafana-release.yaml) | Serves dashboards and Explore. Prometheus is the default datasource and Dex provides browser login. |

Open `https://grafana.${DOMAIN}` over the tailnet and choose Loki in Explore.
Use `{namespace="monitoring"}` for Pod logs and `{job="kubernetes-audit"}` for the K3s API audit log.
Alloy derives namespace, pod and container labels from Pod log paths. It has no Kubernetes API token.

The Grafana Helm chart generates the bootstrap admin password in the `grafana` Secret.
The [Loki and Grafana data claims](storage.yaml) use the default storage class. Keep backups outside the guest when the data matters.

## Monitoring and Alerts

### Grafana Dashboards

Dashboards are provisioned via GitOps:

| Dashboard | Grafana folder | Source | Datasource |
|-----------|----------------|--------|------------|
| Kubernetes / Views / Global (homelab) | Monitoring | ConfigMap `dashboards-homelab-monitoring` | Prometheus |
| Node Exporter Full (homelab) | Monitoring | ConfigMap `dashboards-homelab-node` | Prometheus |
| Falco (homelab) | Security | ConfigMap `dashboards-homelab-security` | Loki |
| Kubescape (homelab) | Security | ConfigMap `dashboards-homelab-security` | Prometheus |
| Trivy Operator (homelab) | Security | ConfigMap `dashboards-homelab-security` | Prometheus |
| Loki / Promtail | default | gnetId 13639 | Loki |
| Loki Kubernetes Logs | default | gnetId 15141 | Loki |

gnetId dashboards use the `default` provider. Homelab dashboards use providers `homelab`, `homelab-node`, and `homelab-security`. Falco events require **Falco → Falcosidekick → Loki** (see `falcosidekick` Helm values).

Requires **kube-prometheus-stack** (Prometheus) enabled and the Prometheus datasource URL in `grafana-release.yaml`.

#### Kubernetes / Node dashboards — CPU panels show “No data”

Prometheus homelab scrape interval is **120s** (`prometheus/base/grafana-release.yaml`). `rate()` needs a window with at least two samples, so panels must use **`[5m]`** (not `$__rate_interval` / 30s). The K8s Global dashboard and Prometheus datasource `timeInterval: 120s` are configured for that.

#### Node Exporter Full — panels showing “No data”

1. **Dashboard variables (top of page):** Set **Job** to `node-exporter` and **Instance** to **All** or your node (`IP:9100`). Top gauges use a **5m** rate window so instant panels work with the 120s scrape interval.
2. **Collectors:** Configured in `prometheus/base/grafana-release.yaml`: `pressure` (PSI), `processes`, `interrupts`, `tcpstat`, `systemd` (D-Bus socket mount + AppArmor `unconfined` on the `node-exporter` container). Reconcile the Prometheus HelmRelease after changing.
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

Login flow: browser → `https://dex.${DOMAIN}/auth` → callback → Grafana exchanges code at in-cluster `http://dex.dex.svc.cluster.local:5556/token`.

Client secret: `kubernetes/infrastructure/loki-stack/overlays/dev/grafana-oidc.secret.enc.yaml` (SOPS). Must match Dex `staticClients` entry.

### Alerting

Configure alerts in Grafana:

1. Go to **Alerting** → **Alert rules**
2. Create new alert rules based on LogQL queries
3. Configure notification channels (Slack, Email, etc.)
