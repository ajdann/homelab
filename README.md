# Homelab

K3s cluster with Flux GitOps, Tailscale private access, and a defense-in-depth security stack. Bootstrap via Ansible over SSH (Proxmox, VPS, bare metal) or local Vagrant.

Setup and configuration: [docs/](docs/).

## Stack (dev)

| Layer | Components |
|-------|------------|
| Core | Tailscale, Flux, Prometheus, Headlamp, Kured, Reloader |
| Security | Falco, Kyverno, Kubescape, Trivy Operator, Policy Reporter |
| Apps | Homepage, Pocket ID (OIDC) |

## Quick start

```bash
cp .env.example .env
make remote-cluster    # or: proxmox-cluster | vagrant-cluster
```

See [docs/setup.md](docs/setup.md) for secrets, kubectl, and GitOps.

## License

[MIT](LICENSE) · [NOTICE](NOTICE)
