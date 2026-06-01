# Homelab

K3s cluster with Flux GitOps, Tailscale access, and a defense-in-depth security stack. Bootstrap via Ansible over SSH (Proxmox, VPS, bare metal) or local Vagrant.

**Docs:** [docs/](docs/) · **Layout:** [AGENTS.md](AGENTS.md) · **Kubernetes:** [kubernetes/AGENTS.md](kubernetes/AGENTS.md)

## Quick start

```bash
cp .env.example .env          # Tailscale OAuth — see docs/tailscale.md
# secrets/: vm_user, vm_ssh_private_key, …

make remote-cluster           # or: proxmox-cluster | vagrant-cluster
make kubeconfig-tailscale     # after Tailscale operator is up
make healthcheck
```

Services: `https://homepage|grafana|headlamp|pocket-id.<TAILSCALE_DOMAIN>`

## What's running (dev)

| Layer | Components |
|-------|------------|
| Core | Tailscale, Flux, Prometheus, Headlamp, Kured, Reloader |
| Security | Falco, Kyverno, Kubescape, Trivy Operator, Policy Reporter |
| Apps | Homepage, Pocket ID (OIDC) |

Enable/disable in `kubernetes/*/overlays/dev/kustomization.yaml`. Full list: [kubernetes/AGENTS.md](kubernetes/AGENTS.md).

## More

| Topic | Doc |
|-------|-----|
| Setup & GitOps | [docs/setup.md](docs/setup.md) |
| Tailscale ACL / kubectl | [docs/tailscale.md](docs/tailscale.md) |
| Security tools & sizing | [docs/security.md](docs/security.md) |
| Pocket ID | [kubernetes/apps/pocket-id/README.md](kubernetes/apps/pocket-id/README.md) |
| Grafana dashboards | [kubernetes/infrastructure/loki-stack/base/README.md](kubernetes/infrastructure/loki-stack/base/README.md) |
| Cursor MCP | [.cursor/MCP.md](.cursor/MCP.md) |

## License

[MIT](LICENSE) · [NOTICE](NOTICE)
