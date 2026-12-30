# ----------------------------
# Global VM resource settings
# ------------------------------------------------------
VM_RESOURCES = {
  "pfsense"     => { 
    cpus: 1, 
    memory: 1024, 
    enabled: false,
    ip: "192.168.222.1"
  },
  "nessus"      => { 
    cpus: 1, 
    memory: 1024, 
    enabled: false,
    ip: "192.168.222.20"
  },
  "haproxy"     => { 
    cpus: 1, 
    memory: 1024, 
    enabled: false,
    ips: ["192.168.222.5", "192.168.222.6"]  # Array for multiple HAProxy instances
  },
  "wazuh" => {
    enabled: false,
    cpus: 4,
    memory: 8192,
    ip: "192.168.222.30",
    ssh_host_port: 22_023,
    dashboard_host_port: 8443
  },
  "honeypot" => {
    enabled: false,
    build_image: false,
    serial_events: false,
    cpus: 1,
    memory: 1024,
    ip: "192.168.225.10",
    tester_ip: "192.168.225.20",
    ssh_host_port: 22_025
  },
  "k3s-master"  => {
    cpus: 6,
    memory: 8000,
    enabled: true,
    # true = skip vagrant-disksize 60GB (faster dev). false = default box behaviour with 60GB disk.
    skip_disk_resize: false,
    # NAT SSH host port (guest always 22). Avoid 2222 — another Vagrant/VM often holds it; auto_correct then breaks `vagrant.exe` + SSH.
    ssh_host_port: 22_022,
    ips: ["192.168.222.10"], # Array for multiple master instances - add more IPs for HA setup
    # VirtualBox NAT forward for API (guest 6443). Off by default — use Tailscale (subnet routes or node DNS) to reach the intnet IP or kubeconfig_api_host.
    forward_api_port: false,
    # Used only when forward_api_port is true (default avoids clash with other local K8s on 6443).
    api_host_port: 16443,
    # Optional kubeconfig server hostname when not using port forward (e.g. MagicDNS). If unset, first master intnet IP is used.
    # kubeconfig_api_host: "k3s-master-1.your-tailnet.ts.net",
  },
  "k3s-worker"  => { 
    cpus: 1, 
    memory: 1024, 
    enabled: false,
    ips: ["192.168.222.11", "192.168.222.12", "192.168.222.13"]  # Array for multiple worker instances
  },
}

# Network configuration
NETWORK_CONFIG = {
  subnet: "192.168.222.0/24",
  gateway: "192.168.222.1",
  dns: ["8.8.8.8", "1.1.1.1"],
  virtualbox_intnet: "k3s-lan"
}
