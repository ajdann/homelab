# Homelab

K3s cluster with Flux GitOps, Tailscale private access, and a defense-in-depth security stack. Bootstrap
via Ansible over SSH (Proxmox, VPS, bare metal) or local Vagrant.

All app ingress enters through **one** node: kernel-mode Tailscale (`:443` passthrough) → **Envoy Gateway**
(TLS via a local `home.lab` CA) → per-app routes. Cilium is the CNI (kube-proxy replaced); Tailscale's
operator is kept only for `kubectl` API access.

## Documentation

Start here, then dive into the topic you need. Full index: **[docs/README.md](docs/README.md)**.

| Doc | What it covers |
|-----|----------------|
| [docs/setup.md](docs/setup.md) | Requirements, secrets, bootstrap, service URLs, kubectl, GitOps |
| [docs/networking.md](docs/networking.md) | Network flow into the cluster: CNI, Tailscale → Envoy Gateway ingress, DNS, network policies |
| [docs/certificates.md](docs/certificates.md) | cert-manager local CA, `*.home.lab` TLS, CA trust, Tailscale API certs |
| [docs/identity.md](docs/identity.md) | Dex OIDC provider, app clients, kube-apiserver OIDC |
| [docs/observability.md](docs/observability.md) | Prometheus, Grafana, Loki, blackbox, metrics-server, Hubble, dashboards |
| [docs/security.md](docs/security.md) | Security stack, edge exposure/firewall, sizing, storage, HA |
| [docs/tailscale.md](docs/tailscale.md) · [docs/SOPS.md](docs/SOPS.md) | Tailscale OAuth/ACL/API proxy · secret encryption |
| [docs/research/](docs/research/README.md) | Investigations, decisions, worked-around issues |

**Project layout & commands:** [AGENTS.md](AGENTS.md) · **Kubernetes manifests:** [kubernetes/AGENTS.md](kubernetes/AGENTS.md)

## Stack (dev)

| Layer | Components |
|-------|------------|
| Platform | Cilium (CNI), Tailscale, Flux, Envoy Gateway, cert-manager, Kured, Reloader |
| Observability | Prometheus, Grafana, Loki, blackbox-exporter, Hubble |
| Security | Falco, Kyverno, Kubescape, Trivy Operator, Policy Reporter |
| Apps / access | Homepage, Headlamp, Dex (OIDC) |

## Quick start

```bash
cp .env.example .env
make remote-cluster    # or: proxmox-cluster | vagrant-cluster
```

See [docs/setup.md](docs/setup.md) for secrets, kubectl, and GitOps.

## License

[MIT](LICENSE) · [NOTICE](NOTICE)
