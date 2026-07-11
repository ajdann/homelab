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

`CiliumNetworkPolicy` per namespace under `kubernetes/infrastructure/network-policies/base`:

- **Ingress**: default-deny; allow control-plane (host/kube-apiserver), the Envoy Gateway
  (`envoy-gateway-system`), Prometheus scraping, blackbox probes, and intra-namespace.
- **Egress**: allow DNS (kube-dns), kube-apiserver, and per-app targets (e.g. `envoy-gateway-system` for
  OIDC discovery to `dex.home.lab`).

Verify drops/flows with Hubble: `hubble observe --namespace <ns> --verdict DROPPED`.

## Reference

- TLS / certificates: [certificates.md](certificates.md)
- OIDC / Dex: [identity.md](identity.md)
- Firewall / edge exposure: [security.md](security.md#edge--ingress-exposure)
- Host firewall (nftables + Cilium + CrowdSec): [security.md](security.md#host-firewall-layered)
