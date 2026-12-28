# Networking & ingress flow

How traffic reaches the cluster and how pods talk to each other. CNI is **Cilium** (kube-proxy replaced);
all app ingress enters through **one** node via kernel-mode Tailscale and the **Envoy Gateway**.

## Ingress flow (browser → app)

```
browser  (hosts file: *.home.lab -> node tailnet IP)
   │  HTTPS :443
   ▼
node kernel Tailscale   tailscale serve --tcp=443  (raw TCP passthrough, tailnet-only)
   │  -> 127.0.0.1:<EG HTTPS NodePort>
   ▼
Envoy Gateway           terminates TLS (*.home.lab cert), routes by Host header
   │  HTTPRoute (hostname -> Service)
   ▼
app Service / pod       grafana, headlamp, homepage, hubble, alertmanager, policy-reporter, dex
```

- **Single entry point** on one node — fast, but not HA. Tailscale is a dumb TCP pipe; **Envoy terminates
  TLS and does the routing**. TLS uses the local `home.lab` CA — see [certificates.md](certificates.md).
- Retiring the old userspace per-service Tailscale ingress proxies is what made the lab fast.

## Components

| Component | Role |
|-----------|------|
| **Cilium** | CNI + `kubeProxyReplacement` (no kube-proxy) + Hubble flow visibility. Bootstrapped via Helm, then Flux-managed. |
| **Tailscale (kernel serve)** | Node-level `tailscale serve --tcp=443` passthrough to the Envoy Gateway. |
| **Tailscale operator** | Now **only** the Kubernetes API proxy (`kubectl` over the tailnet). No per-service ingresses. See [tailscale.md](tailscale.md). |
| **Envoy Gateway** | Pod-based Gateway API (`GatewayClass eg`, `Gateway homelab` in ns `gateway`). Cilium Gateway API was abandoned — [research/cilium-gateway-api-findings.md](research/cilium-gateway-api-findings.md). |
| **HTTPRoutes** | One per app; match `<app>.${DOMAIN}` → backend Service. In `kubernetes/infrastructure/gateway/routes/` and `kubernetes/apps/*/base` (dex, homepage). |
| **CoreDNS** | In-cluster resolution of `*.${DOMAIN}` → the Envoy Gateway service, so backend OIDC clients reach `dex.home.lab`. Custom rule from `coredns-homelab-gateway.yaml`. |
| **Network policies** | Cilium default-deny ingress per namespace (+ egress). See below. |
| **Host firewall** | Layered node protection on the public NIC: nftables backstop (Ansible `host_firewall` role) + Cilium Host Firewall (`CiliumClusterwideNetworkPolicy` on the host endpoint) + CrowdSec. See [security.md](security.md#host-firewall-layered). |

## DNS resolution (three separate paths)

| Resolver | For | `*.home.lab` points to |
|----------|-----|------------------------|
| Browser / your machine | app access | node tailnet IP (your `hosts` file) |
| Node (`/etc/hosts`) | kube-apiserver → `dex.home.lab` OIDC | `127.0.0.1:443` (ServiceLB → Envoy Gateway) |
| CoreDNS (in-cluster) | pods → `dex.home.lab` OIDC discovery | Envoy Gateway Service ClusterIP |

`${DOMAIN}` = `home.lab` (app/ingress domain); `${TS_DOMAIN}` = the tailnet domain (Tailscale-only). Both
are set in the `flux-substitutions` ConfigMap (Ansible).

## Network policies

The active application namespaces come from the [dev overlay](../kubernetes/apps/overlays/dev/kustomization.yaml).
Each has a namespace-wide [Cilium egress policy](https://docs.cilium.io/en/stable/security/policy/intro/).
The table describes intended connections from Git. Live enforcement and application
behavior still need verification.

| Namespace | Workloads and outbound dependencies | Current egress scope |
| --- | --- | --- |
| `homepage` | Homepage uses CoreDNS and the Kubernetes API for its cluster widgets. Tiles and bookmarks are browser links. The [configuration](../kubernetes/apps/homepage/base/configmap.yaml) has no server-side status checks. | [DNS to CoreDNS](../kubernetes/apps/homepage/base/homepage-egress.yaml) for the namespace. Only the Homepage workload can reach the API server. |
| `dex` | Dex serves OIDC to its clients and stores signing keys in a local SQLite PVC. The current static-user setup has no declared outbound identity provider. | [CoreDNS and intra-namespace traffic](../kubernetes/apps/dex/base/dex-egress.yaml). Reassess when introducing an upstream identity provider. |
| `immich` | The server uses Postgres (TCP 5432), Valkey (6379) and machine learning (3003). The bootstrap job calls the Immich API (2283). OIDC discovery and token exchange go to Dex through Envoy. Machine learning may need external model downloads. | [CoreDNS, intra-namespace, Envoy and external TCP 443](../kubernetes/apps/immich/base/immich-egress.yaml). Confirm download destinations and distinguish browser requests before narrowing HTTPS. |

Helm downloads and container image pulls are handled by controllers and the node
runtime. Assess platform namespaces separately before changing their policies.

For [#98](https://github.com/ajdann/homelab/issues/98), verify that Homepage loads
through Envoy and its Kubernetes widget shows data. From the existing Homepage
pod, use an approved ephemeral debug container if needed to verify that an
unrelated HTTPS destination is blocked. Confirm the verdict with
`hubble observe --namespace homepage --verdict DROPPED`.
If a required connection is blocked, capture the verdict and revert the policy
change in Git if the service needs immediate recovery.

## Optional inline Suricata on the K3s host

The default route stays direct from Tailscale Serve to the Envoy NodePort.
Enable the [ingress IPS playbook](../infra/ansible/playbooks/ingress-ips.yaml)
only after verifying host headroom and access in [#68](https://github.com/ajdann/homelab/issues/68)
and [#64](https://github.com/ajdann/homelab/issues/64). It runs on the existing
K3s VM and uses a separate Suricata process capped at 1 GiB.

```text
Tailnet app HTTPS → Tailscale Serve :443 → loopback relay :18443 → Envoy HTTPS NodePort
                                            ↕ nftables NFQUEUE 99
                                               Suricata IPS
```

Both directions of the relay connection are inspected. SSH, Kubernetes API
access, Flux and pod-to-pod traffic stay outside that queue. The queue allows
traffic through if no process is listening. A busy queue can still drop
packets, so verify application access and host resource use before relying on
this profile. Tailscale and the relay originate local TCP connections. Suricata
therefore sees loopback addresses on this path. TLS terminates at Envoy, so
HTTP bodies and paths are unavailable to the IPS. The existing host IDS,
Hubble and Envoy access logs provide separate views of node, pod and HTTP
traffic. IPS EVE events go to Loki as `job="suricata-ips"`. No raw PCAP is
enabled. Public ingress would need to be explicitly routed through an
appropriate inspection point and sized for the expected traffic.

On an already provisioned VM, run from the repository root with the port
reported by `vagrant ssh-config k3s-master-1`:

```bash
ansible-playbook -i infra/ansible/inventory/vagrant.yaml \
  infra/ansible/playbooks/ingress-ips.yaml --limit k3s-master-1 \
  -e ansible_port=22022 -e '{"suricata_ingress_ips_enable":true}'
```

The playbook verifies queue readiness and a TLS handshake through the relay
before changing Tailscale Serve. Verify normal Homepage access and use
`ips-deny.${DOMAIN}` as TLS SNI against the same tailnet IP. Confirm the
blocked event has SID 1000099 in `/var/log/suricata-ips/eve.json` or Loki.
The initial ruleset contains this verification rule only. Use the same
playbook with `false` to restore the direct route before stopping the
relay and IPS. If automation fails, use the console to set
`tailscale serve --bg --tcp=443 tcp://127.0.0.1:<Envoy NodePort>`.
Live behavior is pending in [#99](https://github.com/ajdann/homelab/issues/99).

## Reference

- TLS / certificates: [certificates.md](certificates.md)
- OIDC / Dex: [identity.md](identity.md)
- Firewall / edge exposure: [security.md](security.md#edge--ingress-exposure)
- Host firewall (nftables + Cilium + CrowdSec): [security.md](security.md#host-firewall-layered)
