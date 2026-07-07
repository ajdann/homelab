# Observability

Metrics, logs, synthetic probes, and dashboards. Traces are scaffolded but paused. Everything is scraped
into Prometheus / shipped to Loki and visualised in Grafana.

## Deployed components

| Component | Role / what it provides |
|-----------|-------------------------|
| **kube-prometheus-stack** (`prometheus`) | Prometheus (metrics + recording/alert rules), Alertmanager, node-exporter, kube-state-metrics. The metrics backbone. |
| **Grafana** (via `loki-stack`) | Dashboards + Explore. Datasources: Prometheus, Loki (Tempo kept but paused). OIDC login via Dex. |
| **Loki + Promtail** (`loki-stack`) | Cluster log aggregation and querying. |
| **Falcosidekick → Loki** | Falco runtime-security events shipped as logs (queryable in Grafana). |
| **blackbox-exporter** | Synthetic HTTP probes of in-cluster Service endpoints (`probe_*` metrics: latency by phase, up/down). Isolates "backend slow" vs "gateway/TLS slow". Probes use internal Service URLs (`http_internal`). |
| **metrics-server** | Resource Metrics API — powers `kubectl top`, HPAs, and the Homepage cluster widget. Runs with `hostNetwork` (Cilium/VPS kubelet-scrape path). |
| **Hubble** (Cilium) | Network flow visibility; UI served at `hubble.${DOMAIN}` via the Envoy Gateway. |
| **cilium-metrics** | PodMonitors/ServiceMonitor so Prometheus scrapes Cilium + Hubble metrics. |
| **Envoy Gateway (ingress L7)** | Data-plane RED metrics scraped via PodMonitor (`envoy-gateway/base/podmonitor.yaml`, port 19001 `/stats/prometheus`): request rate, response codes, and upstream latency per route/cluster. Access logs stream as structured JSON to stdout → Loki (via promtail). |
| **Tempo** (paused) | Trace store + Grafana datasource kept; disabled (no trace source while Beyla is off). |
| **Beyla** (paused) | eBPF auto-instrumentation; disabled — Cilium sockmap bypasses the syscall path it reads ([overlay notes](../kubernetes/infrastructure/overlays/dev/kustomization.yaml)). |

## Access

| UI | URL |
|----|-----|
| Grafana | `https://grafana.${DOMAIN}` |
| Alertmanager | `https://alertmanager.${DOMAIN}` |
| Hubble | `https://hubble.${DOMAIN}` |

`${DOMAIN}` = `home.lab` (resolve via your hosts file → node tailnet IP). Grafana login is OIDC via Dex —
see [identity.md](identity.md).

## Ingress L7 (Envoy Gateway)

- **Metrics**: scraped into Prometheus (PodMonitor). Query e.g. `envoy_cluster_upstream_rq{}` for per-route
  request/latency/status.
- **Access logs**: already in Loki (structured JSON via promtail). Example LogQL:
  `{namespace="envoy-gateway-system"} | json | response_code >= 500`.
- **Traces**: not enabled — would require re-enabling **Tempo** and turning on Envoy Gateway OpenTelemetry
  tracing (`EnvoyProxy` telemetry). Optional.

> Note: this is L7 visibility for **ingress** (north-south). East-west L7/Hubble-HTTP needs Cilium's proxy
> datapath, which is blocked on this single node — see [research/cilium-gateway-api-findings.md](research/cilium-gateway-api-findings.md).

## Dashboards

Curated dashboards ship as ConfigMaps and are auto-loaded by Grafana (sidecar). Folders include
**Security** (Falco, Kubescape, Trivy) and infra/health boards. Details:
[../kubernetes/infrastructure/loki-stack/base/README.md](../kubernetes/infrastructure/loki-stack/base/README.md).

## Storage & retention

Prometheus/Loki/Grafana use K3s **local-path** PVCs (sizes in the `loki-stack` HelmRelease). Plan disk for
your retention window; scanners (Kubescape/Trivy) add I/O — see [security.md](security.md).
