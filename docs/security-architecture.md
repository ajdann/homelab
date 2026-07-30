# Security architecture

Visual reference for the homelab's defense-in-depth. These diagrams render on GitHub and are the
interview/walkthrough companion to [SECURITY.md](../SECURITY.md) (narrative), [security.md](security.md)
(what's deployed), [networking.md](networking.md) (ingress), and the trackers in
[research/security-hardening.md](research/security-hardening.md) (enforcement) +
[research/security-observability.md](research/security-observability.md) (detection).

Design principle: **assume-breach** — an attacker with code-exec in a public workload must not be able to
break out, steal credentials, move laterally, or exfiltrate. Every link in the kill chain has a control.

---

## 1. Ingress paths & enforcement layers

There are **two distinct entry paths**. The public path is default-denied at the host; real app traffic
comes in tailnet-only through Tailscale and the Envoy Gateway.

```mermaid
flowchart TD
    atk(["Internet / attacker"]):::ext
    usr(["Admin / user (on tailnet)"]):::ext

    subgraph HOST["Node (Contabo VPS) · host layer"]
        direction TB
        nic["eth0 · public NIC"]:::host
        nft["nftables backstop<br/><i>default-deny public</i><br/>allow: SSH 22, Tailscale 41641, ICMP<br/>(role: host_firewall)"]:::fw
        cs["CrowdSec + nftables bouncer<br/><i>log-driven IP bans</i>"]:::fw
        hfw["Cilium Host Firewall (eBPF)<br/>CCNP host-firewall · <i>enforcing ingress</i>"]:::fw
        sshd["sshd (Ansible mgmt)"]:::host
        tss["tailscale serve :443<br/>(kernel · tailnet-only)"]:::host
    end

    subgraph CLU["K3s cluster · Cilium CNI (kube-proxy replacement)"]
        direction TB
        egw["Envoy Gateway<br/>TLS terminate + HTTPRoutes<br/>+ rate limit (BackendTrafficPolicy)"]:::k8s
        cnp["CiliumNetworkPolicy<br/><i>default-deny ingress (per ns)</i>"]:::fw
        adm["Admission: PSA restricted/baseline<br/>+ Kyverno (enforce)"]:::fw
        pod["Service / Pod<br/>nonroot · caps dropped · seccomp<br/>SA token dropped where unneeded"]:::k8s
    end

    atk -->|"scan / attack"| nic
    nic --> nft
    nft -->|"22 only"| sshd
    nft -.->|"blocked IPs"| cs
    nft --> hfw
    usr -->|"https://*.home.lab"| tss
    tss --> egw
    egw --> cnp
    cnp --> adm
    adm --> pod

    classDef ext fill:#f8d7da,stroke:#842029,color:#000
    classDef fw fill:#fff3cd,stroke:#664d03,color:#000
    classDef host fill:#cfe2ff,stroke:#084298,color:#000
    classDef k8s fill:#d1e7dd,stroke:#0f5132,color:#000
```

**Ordered chain (public edge):** `Internet → nftables backstop → CrowdSec → Cilium Host Firewall`.
**Ordered chain (app ingress):** `tailnet → tailscale serve :443 → Envoy Gateway → CiliumNetworkPolicy → PSA/Kyverno → Pod`.

---

## 2. Assume-breach containment (what a compromised pod can't do)

```mermaid
flowchart LR
    comp["Compromised pod<br/>(RCE in a workload)"]:::bad

    brk["Break out to node"]:::goal
    api["Steal SA token → K8s API"]:::goal
    lat["Reach another namespace"]:::goal
    sec["Read secrets"]:::goal
    exf["Exfiltrate / C2 to internet"]:::goal

    comp --> brk
    comp --> api
    comp --> lat
    comp --> sec
    comp --> exf

    brk -. blocked by .-> c1["PSA restricted/baseline<br/>+ Kyverno: no privileged/hostPath,<br/>drop caps, seccomp"]:::ctrl
    api -. blocked by .-> c2["automountServiceAccountToken:false<br/>+ minimal RBAC<br/>+ egress-deny to kube-apiserver"]:::ctrl
    lat -. blocked by .-> c3["CiliumNetworkPolicy<br/>default-deny INGRESS (per ns)"]:::ctrl
    sec -. blocked by .-> c4["SOPS/Age + etcd encryption at rest<br/>+ RBAC-scoped secret reads"]:::ctrl
    exf -. blocked by .-> c5["CiliumNetworkPolicy<br/>default-deny EGRESS (100% of ns)"]:::ctrl

    classDef bad fill:#f8d7da,stroke:#842029,color:#000
    classDef goal fill:#fff3cd,stroke:#664d03,color:#000
    classDef ctrl fill:#d1e7dd,stroke:#0f5132,color:#000
```

---

## 3. Detection & observability pipeline (single pane = Grafana)

Every layer emits queryable data. Logs land in **Loki**, metrics in **Prometheus**, traces in **Tempo**,
live flows in **Hubble** — all surfaced in **Grafana** (+ Policy Reporter for policy state).

```mermaid
flowchart LR
    subgraph SRC["Signal sources (per layer)"]
        direction TB
        s_nft["nftables exporter<br/>(drop counters)"]:::src
        s_cs["CrowdSec<br/>(metrics + decisions)"]:::src
        s_envoy["Envoy Gateway<br/>(access logs + RED + traces)"]:::src
        s_hub["Cilium Hubble<br/>(flows + verdicts)"]:::src
        s_falco["Falco<br/>(runtime events)"]:::src
        s_audit["K8s API audit log"]:::src
        s_kyv["Kyverno<br/>(policy reports)"]:::src
        s_bb["blackbox exporter<br/>(synthetic probes)"]:::src
    end

    prom[("Prometheus")]:::store
    loki[("Loki")]:::store
    tempo[("Tempo")]:::store
    hubble["Hubble UI"]:::store

    s_nft --> prom
    s_cs --> prom
    s_cs -->|promtail| loki
    s_envoy -->|promtail| loki
    s_envoy --> prom
    s_envoy --> tempo
    s_hub --> prom
    s_hub --> hubble
    s_falco -->|falcosidekick| loki
    s_audit -->|promtail| loki
    s_kyv --> polr["Policy Reporter UI"]:::ui
    s_bb --> prom

    prom --> graf["Grafana<br/>Security Cockpit + per-layer dashboards<br/>+ Alertmanager (rules ready)"]:::ui
    loki --> graf
    tempo --> graf

    hs["scripts/security-smoke-test.sh<br/>(positive + guardrail deny checks)"]:::test
    gha["GitHub Action: external port scan<br/>(off-cluster nmap)"]:::test

    classDef src fill:#cfe2ff,stroke:#084298,color:#000
    classDef store fill:#e2e3e5,stroke:#41464b,color:#000
    classDef ui fill:#d1e7dd,stroke:#0f5132,color:#000
    classDef test fill:#fff3cd,stroke:#664d03,color:#000
```

---

## 4. GitOps & at-rest security

```mermaid
flowchart LR
    dev["Developer"]:::ext -->|"git push (dev branch)"| gh[("GitHub<br/>ajdann/homelab")]:::store
    gh -->|"Flux source-controller<br/>(HTTPS only, egress-locked)"| flux["Flux CD<br/>Kustomize + Helm"]:::k8s
    flux -->|"SOPS decrypt (Age)"| clu["Cluster desired state"]:::k8s
    clu --> enc["etcd · secrets-encryption at rest"]:::store
    ci["CI: gitleaks · trivy · kubesec<br/>checkov · kustomize-validate"]:::test
    dev -.-> ci

    classDef ext fill:#f8d7da,stroke:#842029,color:#000
    classDef k8s fill:#d1e7dd,stroke:#0f5132,color:#000
    classDef store fill:#e2e3e5,stroke:#41464b,color:#000
    classDef test fill:#fff3cd,stroke:#664d03,color:#000
```

---

## Control inventory (diagram → implementation)

| Layer | Control | Where |
|-------|---------|-------|
| Public edge | nftables default-deny backstop | `infra/ansible/roles/host_firewall` |
| Public edge | CrowdSec IDS/IPS + nftables bouncer | `infra/ansible/roles/crowdsec` |
| Host | Cilium Host Firewall (enforcing ingress) | `cilium/base/host-firewall-ccnp.yaml` |
| Ingress | Envoy Gateway (TLS, routes, rate limit) | `infrastructure/gateway`, `infrastructure/envoy-gateway` |
| Network | Default-deny ingress **and** egress (100% ns) | `**/base/*-ingress.yaml` + `*-egress.yaml`, `cilium/base/*-egress.yaml` |
| Admission | PSA restricted/baseline + Kyverno enforce | namespace labels + `infrastructure/kyverno/base/policies` |
| Workload | nonroot, caps dropped, seccomp, no SA token | per-workload securityContext + `automountServiceAccountToken:false` |
| Secrets | SOPS/Age + etcd encryption at rest | `**/overlays/dev/*.secret.enc.yaml`, k3s `secrets-encryption` |
| Platform/CIS | audit logging, protect-kernel-defaults | `infra/ansible/roles/k3s_server` (config.d drop-in + sysctls) |
| Detection | Falco, CrowdSec, audit, Envoy, Hubble → Loki/Prometheus | `infrastructure/{falco,loki-stack,prometheus}` |
| Verification | smoke-test harness + external port scan | `scripts/security-smoke-test.sh`, `.github/workflows/external-port-scan.yml` |
