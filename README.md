# Homelab

A single-node K3s lab for practicing DevSecOps on local hardware. Ansible
configures an Ubuntu guest in VirtualBox. Flux reconciles Kubernetes manifests
from the `dev` branch. Tailscale provides private access to applications.

## Local architecture

This diagram describes the local configuration in Git. Dashed paths are
optional and require separate activation.

```mermaid
flowchart TB
    browser["Browser on the tailnet"]
    git["GitHub repository · dev"]

    subgraph local["Local VirtualBox host"]
        subgraph node["Ubuntu VM · K3s server"]
            serve["Tailscale Serve · TCP 443"]
            ips["Optional Suricata IPS · local TCP relay"]
            hostlogs["Host security events · auditd and Suricata IDS"]

            subgraph cluster["K3s cluster · Cilium networking"]
                envoy["Envoy proxy · TLS termination"]
                apps["Homepage · Dex · Immich"]
                flux["Flux"]
                alloy["Grafana Alloy"]
                loki["Loki"]
                grafana["Grafana"]
            end
        end

        wazuh["Optional Wazuh VM · private SIEM"]
        cowrie["Optional Cowrie VM · local event log"]
        tester["Disposable test client"]
    end

    browser -->|HTTPS over Tailscale| serve
    serve -->|Default path via NodePort| envoy
    serve -.-> ips
    ips -.->|TCP passthrough| envoy
    envoy -->|HTTPRoute| apps

    git -->|Desired state| flux
    flux -->|Reconciles| apps
    hostlogs --> alloy
    alloy -->|Ships events| loki
    grafana -->|Queries| loki
    hostlogs -.->|Suricata events via optional Wazuh agent| wazuh
    tester -.->|Isolated lab network| cowrie
```

Envoy terminates TLS and routes requests to the application. Cilium provides
pod networking and enforces network policy. The optional Suricata IPS inspects
the forwarded TLS connection before Envoy. Cowrie stays on a separate private
test network. Public ingress and honeypot log forwarding are planned work.
See [networking](docs/networking.md) for packet paths and activation steps.

## Security and delivery

| Area | Configuration and evidence |
| --- | --- |
| Delivery | GitHub Actions checks for secrets, Python vulnerabilities and static analysis, and IaC risks. PRs get one results table. Homepage and Dex scans produce a vulnerability report and a CycloneDX SBOM for the same image digest. See [delivery security](docs/delivery-security.md) and [PR #115](https://github.com/ajdann/homelab/pull/115). |
| Access and workload policy | Tailscale for private access, Dex for OIDC, and Kyverno and Cilium policies checked in Git. See [identity](docs/identity.md) and the [Homepage egress change](https://github.com/ajdann/homelab/pull/110). |
| Detection | Suricata IDS and auditd on the host. Alloy sends selected logs to Loki for Grafana queries. The [inline IPS](https://github.com/ajdann/homelab/pull/112), [Wazuh](docs/decisions/0001-wazuh-vm.md) and [Cowrie](docs/decisions/0003-isolate-cowrie.md) profiles require explicit activation. |
| Recovery | An opt-in Ansible playbook prepares encrypted off-node backups of K3s etcd and its server token. The [restore drill](docs/runbooks/incident-response.md#restore-drill) is pending. |

CI evidence is tied to a Git revision. Runtime checks for network enforcement,
optional profiles and recovery are tracked separately in [GitHub issue #64](https://github.com/ajdann/homelab/issues/64),
[#67](https://github.com/ajdann/homelab/issues/67), [#70](https://github.com/ajdann/homelab/issues/70),
[#97](https://github.com/ajdann/homelab/issues/97) and [#99](https://github.com/ajdann/homelab/issues/99).

## Explore or run locally

Render the desired manifests from a checkout of `dev` with Kustomize. This
does not require a VM or a running cluster.

```sh
kustomize build kubernetes/clusters/homelab
```

For provisioning, see the [setup guide](docs/setup.md) and its local
VirtualBox path. Review the [VM profiles](infra/vagrant/config/vm_resources.rb)
and [Ansible requirements](docs/ansible-dependencies.md) first. Start with the
[documentation index](docs/README.md) for ADRs, security controls and runbooks.

## License

[MIT](LICENSE) · [NOTICE](NOTICE)
