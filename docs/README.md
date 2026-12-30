# Documentation

Start with the [local architecture](../README.md#local-architecture) for an
overview. Use [setup](setup.md) to build the lab and [networking](networking.md)
to trace traffic. Configuration describes intended behavior.
Runtime checks belong to the revision and environment where they ran.

## Architecture decisions

- [0001 - Run Wazuh on a separate VM](decisions/0001-wazuh-vm.md) (accepted)
- [0002 - Inspect the K3s ingress relay inline](decisions/0002-inspect-k3s-ingress.md) (proposed)
- [0003 - Keep the Cowrie decoy in a disposable VM](decisions/0003-isolate-cowrie.md) (proposed)

## Contributing

[Delivery security and documentation practices](delivery-security.md)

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

## Operations

- [SRE - missing or stale telemetry](runbooks/telemetry.md)
- [Security - incident response, emergency access and recovery](runbooks/incident-response.md)
- [Private Grafana evidence imports](../security/evidence/README.md)

### Operator references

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
