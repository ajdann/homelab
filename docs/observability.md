# Observability

Metrics, logs, synthetic probes, and dashboards. Traces are scaffolded but paused. Everything is scraped
into Prometheus / shipped to Loki and visualised in Grafana.

## Deployed components

| Component | Role / what it provides |
|-----------|-------------------------|
| **kube-prometheus-stack** (`prometheus`) | Prometheus (metrics + recording/alert rules), Alertmanager, node-exporter, kube-state-metrics. The metrics backbone. |
| **Grafana** | Dashboards + Explore. Datasources: Prometheus, Loki (Tempo kept but paused). OIDC login via Dex. |
| **Loki + Alloy** | Cluster log aggregation and querying. |
| **Falcosidekick → Loki** | Falco runtime-security events shipped as logs (queryable in Grafana). |
| **blackbox-exporter** | Synthetic HTTP probes of in-cluster Service endpoints (`probe_*` metrics: latency by phase, up/down). Isolates "backend slow" vs "gateway/TLS slow". Probes use internal Service URLs (`http_internal`). |
| **metrics-server** | Resource Metrics API — powers `kubectl top`, HPAs, and the Homepage cluster widget. Runs with `hostNetwork` (Cilium/VPS kubelet-scrape path). |
| **Hubble** (Cilium) | Network flow visibility; UI served at `hubble.${DOMAIN}` via the Envoy Gateway. |
| **cilium-metrics** | PodMonitors/ServiceMonitor so Prometheus scrapes Cilium + Hubble metrics. |
| **Envoy Gateway (ingress L7)** | Data-plane RED metrics scraped via PodMonitor (`envoy-gateway/base/podmonitor.yaml`, port 19001 `/stats/prometheus`): request rate, response codes, and upstream latency per route/cluster. Access logs stream as structured JSON to stdout → Loki (via Alloy). |
| **Tempo** | Trace store (OTLP gRPC :4317). Receives ingress request traces from Envoy Gateway; queried by Grafana (Tempo datasource, trace→logs to Loki). |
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
- **Access logs**: already in Loki (structured JSON via Alloy). Example LogQL:
  `{namespace="envoy-gateway-system"} | json | response_code >= 500`.
- **Traces**: **enabled** — Envoy Gateway OpenTelemetry tracing (`EnvoyProxy.telemetry.tracing`, 100%
  sampling) exports OTLP → **Tempo**. Each ingress request produces a trace (`service.name=homelab.gateway`)
  with gateway + upstream/backend timing; view in Grafana → **Explore → Tempo** (search `service.name`),
  and jump to the matching Loki access log via trace→logs. Config:
  `kubernetes/infrastructure/envoy-gateway/base/envoy-proxy.yaml`.

- **Service graph**: Tempo's metrics-generator derives `traces_service_graph_*` + `traces_spanmetrics_*`
  into Prometheus (remote-write), viewable in Grafana → Explore → Tempo → **Service Graph**. A `peer.service`
  tag on the Envoy spans (the requested host) makes Tempo draw a virtual node per backend, so the graph is a
  hub-and-spoke: `user → homelab.gateway → {grafana,dex,headlamp,homepage,hubble,alertmanager}.home.lab`.
  (Edge direction is approximate — it's synthesised from single-tier ingress spans, not real backend spans.)
  For a live L3/L4 map of all cluster traffic, **Hubble UI** (`hubble.${DOMAIN}`) is still the richer view.

> Scope: this traces **ingress** (north-south) requests — the user-facing request + backend response time,
> covering essentially all the (single-tier) apps. It does not capture east-west app→app spans (that needs
> Beyla, blocked by Cilium sockmap, or per-app instrumentation) — see
> [research/cilium-gateway-api-findings.md](research/cilium-gateway-api-findings.md).

## Dashboards

From Homelab Overview choose **Security** for the operator view. **Presentation**
opens aggregate panels for a supervised walkthrough. Grafana loads these
[dashboard files](../kubernetes/infrastructure/loki-stack/base/dashboards/) through
the Helm file provider. Keep the whole instance private. Hiding fields or
providing a Viewer role does not isolate the underlying data sources.
Use reviewed, cropped screenshots for a public portfolio.

| Evidence | What to check before presenting |
| --- | --- |
| Firewall, CrowdSec, Suricata and Hubble | Distinguish exporter availability, observed packet decisions, signature matches and inline blocks. The relay can hide source IPs. |
| Dex, Envoy and Ubuntu | Separate discovery reachability, request status and actual access events. The probes originate inside K3s. |
| K3s, Kyverno, Trivy Operator and Falco | Compare the policy snapshot, pod readiness, failed controls and runtime detections. Check actual admission results in Policy Reporter. |
| Lynis | Read the timestamp and warning count of the last successful audit together. A blank panel means no success was observed in Loki. Inspect the host journal for errors. |
| CI and supply chain | Compare the hourly snapshot against the dev SHA. A skipped or advisory job says nothing about the absence of findings. Confirm the imported SBOM digest. |
| Wazuh | Open [Wazuh](../infra/vagrant/wazuh/README.md) on the VM host. In Threat Hunting, trace a Suricata finding to its agent, rule and source event. |
| ZAP and Cowrie | Import a fresh ZAP summary for the approved baseline. Cowrie contributes categories and pseudonymous session IDs during a private exercise. |

An empty panel is inconclusive. Check the selected window, source and last
ingestion time. Open **Investigate this window** in Security Cockpit to view the event timeline for the selected period. Use **Security Flow Map** to review traffic. See [incident response](runbooks/incident-response.md).
Before using the dashboards, compare a known event with each source, check
behavior with missing input and review the visible fields. Revert the dashboard
files, home links and ConfigMap registration together to restore the old view.

## Storage & retention

Prometheus/Loki/Grafana use K3s **local-path** PVCs (sizes in the observability PVC manifests). Plan disk for
your retention window; scanners (Kubescape/Trivy) add I/O — see [security.md](security.md).
