# Single-node K3s homelab on Proxmox (host: ~23 GB RAM, 4 CPUs, ~432 GB disk).
# VM gets ~19 GB RAM / 3 cores / 120 GB disk; remainder stays on the Proxmox node.
lxc_template = "local:vztmpl/alpine-3.22-default_20250617_amd64.tar.xz"

vms = {
  "k3s-master-1" = {
    name       = "k3s-master-1"
    vmid       = 100
    memory     = 19456
    balloon    = 2048
    cores      = 3
    sockets    = 1
    ipconfig0  = "ip=192.168.1.200/24,gw=192.168.1.1"
    disk_size  = "120G"
    template   = "debian12-cloudinit"
    tags       = "k3s-master"
    nameserver = "1.1.1.1"
  }
}
