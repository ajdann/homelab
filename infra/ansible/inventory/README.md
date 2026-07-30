# Ansible inventories

Pick a **remote SSH target** with `INVENTORY=<name>` on Make/Ansible commands. Each file keeps its own IPs, user, and TLS SANs — no editing when you switch hosts.

| File | Use case |
|------|----------|
| `home-lan.yaml` | LAN K3s VM (e.g. Proxmox `192.168.1.200`), `secrets/vm_user` |
| `contabo.yaml` | Contabo VPS (`root`, public IP) |
| `vagrant.yaml` | Local VirtualBox (`make vagrant-cluster`) |
| `hosts.yaml` | Multi-node + HAProxy scaffold (Proxmox Terraform path) |

## Examples

```bash
# One-command full deploy (recommended for VPS cold start)
make contabo-cluster
make home-lan-cluster

# Or explicitly:
make remote-cluster INVENTORY=contabo

# Optional default in secrets/.env (gitignored):
# HOMELAB_INVENTORY=contabo
```

## Add another server

Copy `home-lan.yaml` → `my-vps.yaml`, edit `ansible_host` / `kubernetes_vip` / `kubernetes_tls_sans`, then:

```bash
make remote-cluster INVENTORY=my-vps
```

`single-node.yaml` is deprecated (alias for `home-lan`); prefer named inventories.
