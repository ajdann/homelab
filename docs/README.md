# Documentation

Topic-per-file docs describing what is deployed and what it provides. Start with **setup**, then read the
platform topics as needed.

## Getting started

| Doc | Contents |
|-----|----------|
| [setup.md](setup.md) | Requirements, secrets, bootstrap (`make ... -cluster`), service URLs, `kubectl`, GitOps |

## Platform & architecture

| Doc | Contents |
|-----|----------|
| [networking.md](networking.md) | **Network flow into the cluster**: Cilium CNI, Tailscale → Envoy Gateway ingress path, DNS, network policies |
| [certificates.md](certificates.md) | cert-manager local CA, `*.home.lab` TLS, who trusts the CA, Tailscale API certs |
| [identity.md](identity.md) | Dex OIDC provider, app clients, kube-apiserver OIDC |
| [observability.md](observability.md) | Prometheus, Grafana, Loki, blackbox, metrics-server, Hubble, dashboards |
| [security.md](security.md) | Security stack, edge exposure/firewall, sizing, storage, HA |
| [security-hardening.md](security-hardening.md) | **Living tracker/roadmap** for tightening the homelab (pre-public-exposure + multi-user): done/in-progress/planned + host-firewall audit→enforce runbook |

## Operations

| Doc | Contents |
|-----|----------|
| [tailscale.md](tailscale.md) | OAuth, ACL grants, Kubernetes API proxy, troubleshooting |
| [SOPS.md](SOPS.md) | Secret encryption (SOPS + Age) |
| [k3s/README.md](k3s/README.md) | K3s install path, kube-apiserver OIDC |
| [headlamp/README.md](headlamp/README.md) | Headlamp OIDC (Dex) + RBAC |

## Research & findings

| Doc | Contents |
|-----|----------|
| [research/](research/README.md) | Investigations, decisions, worked-around issues (e.g. why Envoy Gateway over Cilium Gateway API) |

---

**Kubernetes manifests:** [../kubernetes/AGENTS.md](../kubernetes/AGENTS.md) ·
**Project layout & commands:** [../AGENTS.md](../AGENTS.md) ·
**Debug scripts:** [../scripts/debugging/README.md](../scripts/debugging/README.md)
