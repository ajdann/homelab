# Security stack

Defense in depth: network access, policy, runtime detection, compliance scanning, and observability.

## Active components (dev overlay)

Gate: `kubernetes/infrastructure/overlays/dev/kustomization.yaml` and `kubernetes/apps/overlays/dev/kustomization.yaml`.


| Tool                | Role                                                   |
| ------------------- | ------------------------------------------------------ |
| **Tailscale**       | Zero-trust access; no public Kubernetes API            |
| **Kyverno**         | Policy engine (audit mode in dev)                      |
| **Policy Reporter** | Policy violation UI                                    |
| **Falco**           | Runtime syscall / K8s audit anomalies                  |
| **Falcosidekick**   | Falco events → Loki                                    |
| **Kubescape**       | **Disabled** — overlapped Trivy (config/compliance); use its CLI on-demand for MITRE ATT&CK |
| **Trivy Operator**  | Config-audit, RBAC & infra assessment + CIS/NSA/PSS compliance (image CVE scan off — see note) |
| **Wazuh**           | SIEM / FIM — **commented out** in dev overlay (heavy)  |
| **Nessus**          | Optional external Vagrant VM, not in cluster manifests |


### Image vulnerability scanning: intentionally off

Trivy's image CVE scanner (`vulnerabilityScannerEnabled: false`) and Kubescape's image-vuln path
are **disabled on purpose**. This homelab builds no images, so image CVEs are mostly un-actionable
(the only fix is bumping the upstream chart) and the per-image scan jobs are the heaviest workload.
We keep only the scanners whose findings are actionable on our own manifests/cluster — **config
audit, RBAC, infra assessment, CIS compliance** (Trivy) and **NSA/MITRE/CIS posture** (Kubescape).

Image freshness (the real remediation for third-party CVEs) is handled by **Renovate**, which opens
chart/image-bump PRs against `dev` — see [renovate.json5](../renovate.json5). To restore image CVE
visibility, set `vulnerabilityScannerEnabled: true` in the Trivy HelmRelease (the colocated
`.trivyignore` + `ignorePolicy` there stay dormant until then).

pfSense export: `infra/pfsense/pfsense-config.xml`

## Edge / ingress exposure

All app ingress funnels through a **single entry point**: the node's kernel-mode `tailscale serve` on `:443`
(tailnet-only) does TCP passthrough to the **Envoy Gateway** HTTPS NodePort, which terminates TLS with the
local `home.lab` CA and routes by hostname (`*.home.lab`). Apps are reachable only over the tailnet (plus a
hosts-file entry); no per-service Tailscale ingresses remain — the operator serves **only** the kube-API proxy.

- **Firewall requirement (important):** the Envoy Gateway proxy Service is type `LoadBalancer`, so k3s
ServiceLB binds host `:443` (and the `30000–32767` NodePort range) on **all** interfaces, including the
public VPS IP. The firewall / pfSense **must block** `:443` **and the NodePort range from the public internet**
so the only ingress path is the tailnet. Verify: `kubectl -n envoy-gateway-system get svc` (LoadBalancer),
and from outside the tailnet confirm `:443` is not reachable.
- **Single point of failure:** one node's Tailscale + one Envoy proxy front everything (no HA). Acceptable for
a single-node homelab; if that node/Tailscale restarts, all app ingress blips until it recovers.
- **apiserver OIDC linchpin:** the kube-apiserver reaches `dex.home.lab` via `/etc/hosts` → `127.0.0.1:443`
(ServiceLB). If the Gateway Service is switched away from `LoadBalancer`, both the browser path and
Headlamp's cluster login break.

Grafana security dashboards (Falco, Kubescape, Trivy): **Security** folder — [../kubernetes/infrastructure/loki-stack/base/README.md](../kubernetes/infrastructure/loki-stack/base/README.md).

## Hardware sizing (single node, full stack)


| Profile     | vCPU | RAM   | Disk   | ~Cost/mo |
| ----------- | ---- | ----- | ------ | -------- |
| Minimum     | 8    | 24 GB | 120 GB | €15–20   |
| Recommended | 12   | 48 GB | 200 GB | €26      |
| + Wazuh     | 16   | 64 GB | 250 GB | €46      |


Stagger Kubescape and Trivy scan windows on smaller nodes. Overlay comments: `kubernetes/infrastructure/overlays/dev/kustomization.yaml`.

## Storage69

K3s **local-path** provisioner. Grafana/Loki PVCs — sizes in `kubernetes/infrastructure/loki-stack/base/helm-release.yaml`. Plan **120 GB+** with Wazuh or long log retention.

## High availability (optional)

Multi-master + HAProxy/Keepalived scaffold: `infra/ansible/inventory/hosts.yaml`. Default path is **single-node** (`single-node.yaml`).