# Security stack

Defense in depth: network access, policy, runtime detection, compliance scanning, and observability.

## Active components (dev overlay)

Gate: `kubernetes/infrastructure/overlays/dev/kustomization.yaml` and `kubernetes/apps/overlays/dev/kustomization.yaml`.

| Tool | Role |
|------|------|
| **Tailscale** | Zero-trust access; no public Kubernetes API |
| **Kyverno** | Policy engine (audit mode in dev) |
| **Policy Reporter** | Policy violation UI |
| **Falco** | Runtime syscall / K8s audit anomalies |
| **Falcosidekick** | Falco events → Loki |
| **Kubescape** | Scheduled config + image vuln scans (weekly, not 24/7) |
| **Trivy Operator** | CIS compliance (replaces kube-bench) |
| **Wazuh** | SIEM / FIM — **commented out** in dev overlay (heavy) |
| **Nessus** | Optional external Vagrant VM, not in cluster manifests |

pfSense export: `infra/pfsense/pfsense-config.xml`

Grafana security dashboards (Falco, Kubescape, Trivy): **Security** folder — [../kubernetes/infrastructure/loki-stack/base/README.md](../kubernetes/infrastructure/loki-stack/base/README.md).

## Hardware sizing (single node, full stack)

| Profile | vCPU | RAM | Disk | ~Cost/mo |
|---------|------|-----|------|----------|
| Minimum | 8 | 24 GB | 120 GB | €15–20 |
| Recommended | 12 | 48 GB | 200 GB | €26 |
| + Wazuh | 16 | 64 GB | 250 GB | €46 |

Stagger Kubescape and Trivy scan windows on smaller nodes. Overlay comments: `kubernetes/infrastructure/overlays/dev/kustomization.yaml`.

## Storage

K3s **local-path** provisioner. Grafana/Loki PVCs — sizes in `kubernetes/infrastructure/loki-stack/base/helm-release.yaml`. Plan **120 GB+** with Wazuh or long log retention.

## High availability (optional)

Multi-master + HAProxy/Keepalived scaffold: `infra/ansible/inventory/hosts.yaml`. Default path is **single-node** (`single-node.yaml`).
