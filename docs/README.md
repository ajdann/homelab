# Documentation

Brief, topic-per-file docs describing what is deployed and what it provides.

| Guide | Contents |
|-------|----------|
| [setup.md](setup.md) | Bootstrap, secrets, service URLs, kubectl, GitOps |
| [networking.md](networking.md) | Network flow into the cluster: Cilium CNI, Tailscale → Envoy Gateway ingress, DNS, network policies |
| [certificates.md](certificates.md) | cert-manager local CA, `*.home.lab` TLS, CA trust, Tailscale API certs |
| [identity.md](identity.md) | Dex OIDC provider, app clients, kube-apiserver OIDC |
| [observability.md](observability.md) | Prometheus, Grafana, Loki, blackbox, metrics-server, Hubble, dashboards |
| [security.md](security.md) | Security tools, edge exposure/firewall, sizing, storage, HA |
| [tailscale.md](tailscale.md) | OAuth, ACL grants, API proxy, troubleshooting |
| [SOPS.md](SOPS.md) | Secret encryption (SOPS + Age) |
| [k3s/README.md](k3s/README.md) | K3s install path, apiserver OIDC |
| [headlamp/README.md](headlamp/README.md) | Headlamp OIDC (Dex) and RBAC |
| [cilium-gateway-api-findings.md](cilium-gateway-api-findings.md) | Why Cilium Gateway API was abandoned for Envoy Gateway |

**Kubernetes manifests:** [kubernetes/AGENTS.md](../kubernetes/AGENTS.md)  
**Project layout & commands:** [AGENTS.md](../AGENTS.md)  
**Debug scripts:** [scripts/debugging/README.md](../scripts/debugging/README.md)
