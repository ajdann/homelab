# 📖 Project Overview

This project aims to build a secure and accessible Kubernetes-based homelab environment combined with Tailscale VPN for private, encrypted access over the internet. The setup focuses on defense-in-depth security practices with comprehensive monitoring, vulnerability assessment, and policy enforcement.

## Architecture Overview

```mermaid
graph TB
    subgraph "Network Security Layer"
        PF[pfSense Firewall]
        TS[Tailscale VPN]
    end

    subgraph "K3s Kubernetes Cluster"
        direction TB
        subgraph "Security Tools"
            WZ[Wazuh SIEM]
            FL[Falco Runtime Security]
            KY[Kyverno Policy Engine]
            KB[Kube-bench CIS Benchmark]
        end

        subgraph "Applications"
            HP[Homepage]
            APP1[App 1]
            APP2[App 2]
        end

        subgraph "Infrastructure"
            FX[Flux GitOps]
            TS_OP[Tailscale Operator]
        end
    end

    subgraph "External Security"
        NS[Nessus Vulnerability Scanner]
    end

    Internet --> PF
    PF --> TS
    TS --> K3s
    NS -.-> K3s
    NS -.-> PF

    WZ --> FL
    WZ --> KY
    FL --> APP1
    FL --> APP2
    KY --> APP1
    KY --> APP2
```

## Demo Setup: K3s Cluster with Flux (Remote or Vagrant)

The **remote** workflow uses Ansible over SSH to your cluster node (Proxmox VM, home server, VPS, etc.); inventory and secrets are in `infra/ansible/inventory/single-node.yaml` and `secrets/`. For a **local** demo, Vagrant can be used. Both use **Ansible** and a **Makefile**.

---

### ✅ Requirements

Make sure the following tools are installed on your host machine:

- [Vagrant](https://www.vagrantup.com/)
- [VirtualBox](https://www.virtualbox.org/) (or another Vagrant-compatible provider)
- [Ansible](https://www.ansible.com/)
- [GNU Make](https://www.gnu.org/software/make/)

---

#### 1. Set up Tailscale OAuth

[Go to Tailscale setup](#tailscale-setup)

#### 2. Set up env vars

- Copy `.env.example` to `.env`:
  ```bash
  cp .env.example .env
  ```
- Edit `.env` and fill in the required values:
  - Tailscale Client ID
  - Tailscale Client Secret
  - Tailscale Domain

#### 2. Start the VM (local only) or use your remote node

- **Remote node:** Ensure the machine is running and that `secrets/` (vm_user, vm_ssh_private_key, etc.) and inventory (`ansible_host`) are set. Skip to step 3.
- **Local (Vagrant):**
  ```bash
  make vagrant-cluster   # VirtualBox: Vagrant up + in-VM provisioning (K3s, Flux, …)
  # or
  make up                # Start all enabled VMs (see infra/vagrant/config/vm_resources.rb)
  ```

#### 3. Bootstrap the cluster (remote workflow only)

```bash
make remote-cluster      # SSH Ansible: K3s + Flux/GitOps + OIDC + healthcheck
```

**Proxmox fresh install:** `make proxmox-cluster` (terraform apply + remote-cluster).

#### 4. Access the Home Page

Once the cluster is bootstrapped, open the following URL in your browser:
http://homepage.YOUR_DOMAIN

> Replace `YOUR_DOMAIN` with the actual domain you configured in your `.env` file.

#### 5. Useful commands

Run `make` to see all available commands. Quick reference:

```bash
make status              # Show VM status
make ssh                 # SSH into k3s-master-1
make ssh VM=nessus       # SSH into a specific VM
make provision           # Re-run provisioners on k3s-master-1
make halt                # Stop all VMs
make destroy VM=name     # Destroy a specific VM
make healthcheck         # Run healthcheck (remote cluster)
make vagrant-healthcheck # Run healthcheck (Vagrant in-VM)
```

### Tailscale Setup

The Tailscale operator requires OAuth credentials to function. These credentials need to be created manually as a Kubernetes secret. Follow these steps:

#### 1. Create an OAuth Client

- Go to https://login.tailscale.com/admin/settings/oauth
- Click **"Create OAuth Client"**
- Grant scopes: **Devices → Read**, **Auth Keys → Write**
- Copy the Client ID and Client Secret into `secrets/.env`:
  ```
  TAILSCALE_CLIENT_ID=<client_id>
  TAILSCALE_CLIENT_SECRET=<client_secret>
  TAILSCALE_DOMAIN=<tailnet-name>.ts.net
  ```

#### 2. Enable HTTPS Certificates

> ⚠️ Required for the Kubernetes API server proxy to provision TLS certificates.

- Go to https://login.tailscale.com/admin/dns
- Scroll to **"HTTPS Certificates"** and click **Enable**

#### 3. Configure ACL Tags and Grants

Go to https://login.tailscale.com/admin/acls/file and ensure the following sections exist:

**Tag owners** (devices the operator can tag):
```json
"tagOwners": {
  "tag:k8s-operator": ["autogroup:admin"],
  "tag:k8s":          ["autogroup:admin"],
},
```

**Grants** (Kubernetes API access over Tailscale):
```json
"grants": [
  {
    "src": ["autogroup:admin"],
    "dst": ["tag:k8s-operator"],
    "ip":  ["tcp:443"],
    "app": {
      "tailscale.com/cap/kubernetes": [{
        "impersonate": {
          "groups": ["system:masters"],
        },
      }],
    },
  },
],
```

> **Why one combined grant?** Tailscale requires the `ip` (network access) and `app` (impersonation capability) rules to be in the **same grant entry** to work correctly. Splitting them into two separate grants causes TLS handshake failures.

> **Why `system:masters`?** This maps your Tailscale admin identity to the Kubernetes `cluster-admin` ClusterRole via the `ClusterRoleBinding` in `kubernetes/core/tailscale/base/rbac.yaml`. Adjust the group and binding if you want finer-grained access.

#### 4. Access the Cluster via Tailscale

After bootstrapping the cluster and the Tailscale operator pod is running:

```bash
# Generate a kubeconfig that routes through the Tailscale proxy
tailscale configure kubeconfig tailscale-operator

# Verify access
kubectl get nodes
```

The kubeconfig points to `https://tailscale-operator.<tailnet>.ts.net` — accessible from any device on your tailnet with no port forwarding required.

> **Troubleshooting:** If you see `TLS handshake timeout`, check that:
> 1. HTTPS certificates are enabled (step 2 above)
> 2. The `grants` section combines `ip` and `app` in a single entry (step 3 above)
> 3. No stale `tailscale-operator` device exists in https://login.tailscale.com/admin/machines — if there is one (from a previous run), delete it, then restart the operator pod: `kubectl rollout restart deployment/operator -n tailscale`

## Storage

TODO

## Security

This homelab implements a multi-layered security approach covering network, infrastructure, runtime, and compliance aspects.
Security Architecture
The security stack follows defense-in-depth principles:

1. **Network Security** - Perimeter protection and secure access
2. **Infrastructure Security**- Kubernetes hardening and compliance
3. **Runtime Security** - Real-time threat detection and response
4. **Policy Enforcement** - Automated security policy management
5. **Vulnerability Managemen**t - Regular security assessments

### Security Tools

#### Network Security

##### pfSense Firewall

**Purpose**: Network perimeter security and traffic filtering

**Features**:

- Stateful packet filtering
- VPN termination
- Intrusion detection/prevention (IDS/IPS)
- Traffic shaping and monitoring

**Integration**: Acts as the primary gateway protecting the entire homelab infrastructure

#### Tailscale VPN

**Purpose**: Zero-trust network access and secure remote connectivity

**Features**:

- WireGuard-based mesh VPN
- Identity-based access control
- End-to-end encryption
- Automatic key rotation

**Integration**: Provides secure access to Kubernetes services without exposing them to the internet

### Vulnerability Management

#### Nessus Vulnerability Scanner

**Purpose**: Comprehensive vulnerability assessment and compliance scanning

**Features**:

- Network and host vulnerability scanning
- Configuration auditing
- Compliance reporting (PCI DSS, NIST, CIS)
- Risk prioritization

**Usage**: Regular scans of the entire infrastructure to identify security weaknesses

### Security Information and Event Management (SIEM)

#### Wazuh

**Purpose**: Centralized security monitoring, log analysis, and threat detection

**Features**:

- Log aggregation and analysis
- File integrity monitoring (FIM)
- Rootkit detection
- Security compliance monitoring
- Integration with threat intelligence feeds

**Deployment**: Monitors both Kubernetes cluster activities and host-level events

### Runtime Security

#### Falco

**Purpose**: Runtime security monitoring for Kubernetes workloads
**Features**:

- Anomaly detection using syscall monitoring
- Kubernetes audit event analysis
- Real-time alerting for suspicious activities
- Custom rule engine for threat detection

**Integration**: Sends alerts to Wazuh SIEM for centralized security event management

### Policy Enforcement

#### Kyverno

**Purpose**: Kubernetes-native policy engine for security and governance
**Features**:

- Pod Security Standards enforcement
- Resource validation and mutation
- Image scanning integration
- Network policy automation
- Configuration drift prevention

**Policies Implemented**:

- Require non-root containers
- Enforce resource limits
- Block privileged containers

### Compliance & Hardening

**Kube-bench** (Planned Implementation)
**Purpose**: CIS Kubernetes Benchmark compliance verification
**Features**:

- Automated security configuration checks
- CIS benchmark compliance reporting
- Integration with CI/CD pipelines
- Remediation guidance

**Future Integration**: Will be implemented to ensure Kubernetes cluster adheres to security best practices

## High Availability

This homelab uses HAProxy and Keepalived to provide high availability for the Kubernetes API server. This ensures that the cluster remains accessible even if one of the HAProxy servers fails.

### How It Works

The high availability setup is based on a floating virtual IP (VIP) address that is managed by Keepalived. Here's a step-by-step breakdown of how it works:

1.  **VRRP Group:** The two HAProxy VMs, both running Keepalived, form a VRRP (Virtual Router Redundancy Protocol) group. This group is identified by a unique `virtual_router_id`.

2.  **Master and Backup:** Within the VRRP group, one server is elected as the **MASTER** and the other as the **BACKUP**. This election is based on the `priority` value in the Keepalived configuration. The server with the higher priority becomes the MASTER.

3.  **ARP Announcements:** The MASTER server sends out ARP (Address Resolution Protocol) announcements to the network. These announcements tell the network switch to associate the virtual IP address with the MASTER server's MAC address.

4.  **Network Switch:** The network switch updates its MAC address table, and all traffic destined for the virtual IP is sent to the MASTER HAProxy VM.

5.  **Health Checks:** The MASTER and BACKUP servers constantly communicate with each other. The BACKUP server listens for advertisements from the MASTER.

6.  **Failover:** If the BACKUP server stops hearing from the MASTER, it assumes the MASTER is down.

7.  **Taking Over:** The BACKUP server transitions to the MASTER state and sends out its own ARP announcements, claiming the virtual IP.

8.  **Switch Update:** The network switch updates its MAC address table again, and all traffic for the virtual IP is sent to the new MASTER.

This entire process happens automatically and very quickly, ensuring a seamless failover from the perspective of the clients accessing the Kubernetes API.

## License

This repository is licensed under the [MIT License](LICENSE). See [NOTICE](NOTICE) for third-party components (Grafana dashboards, Wazuh manifests, and similar).
