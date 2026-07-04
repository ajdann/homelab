# Cilium Gateway API — co-located envoy→backend bug (investigation & decision)

**Status:** Cilium Gateway API abandoned for this homelab; replaced by **Envoy Gateway** (pod-based) behind the node kernel `tailscale serve`. Cilium is kept as the **CNI** (kube-proxy replacement), just not as the ingress/Gateway.

**Date:** 2026-07-04 · **Cluster:** single-node K3s (Contabo), Cilium `1.19.5`, tunnel (VXLAN) routing, `kubeProxyReplacement: true`.

## Symptom
Request path: browser → node kernel `tailscale serve` :443 → **Cilium Gateway (cilium-envoy)** :8080 → backend pod.
Every hop works **except envoy → backend pod**. Envoy returns:

```
HTTP/1.1 503 Service Unavailable
upstream connect error or disconnect/reset before headers. reset reason: connection timeout
```

Envoy admin (`/var/run/cilium/envoy/sockets/admin.sock` → `/clusters`) shows the correct endpoint but failing connects:

```
gateway/cilium-gateway-homelab/monitoring:loki-stack-grafana:80::10.42.0.185:3000::cx_connect_fail::N
```

## What works (so the pod/CNI/policy are fine)
- `host → pod:3000` (curl from the node): OK (`{"database":"ok"}`)
- `host → ClusterIP:80`: OK
- **`pod → pod` / `pod → ClusterIP`** (throwaway `curlimages/curl` pod → Grafana): **OK** — proves normal pod-to-pod networking is healthy.
- Prometheus scraping all pods, all app-to-app traffic, Flux/Helm: OK.

Only **`cilium-envoy` (host netns) → co-located backend pod** fails.

## Root cause
`cilium-envoy` is **always** a hostNetwork DaemonSet. Its L7-proxy upstream connection to a backend gets Cilium's proxy datapath handling (proxy `fwmark`, ip rule `from all fwmark 0x200/0xf00 lookup 2004` → `local default dev lo`). On a **single node** the gateway envoy and the backend pod are **co-located**, and that egress is not delivered → connection timeout. Upstream issues:
- https://github.com/cilium/cilium/issues/33243 (ServiceMesh 503 when Envoy and App co-located with BPF host routing)
- https://github.com/cilium/cilium/issues/30510 (GatewayAPI times out; multiple 1.17.4 reports, unresolved)
- https://github.com/cilium/cilium/issues/20942

Our single-node topology *triggers* it (envoy + every pod always co-located). It is Cilium proxy-datapath code, not our config.

## What we ruled out (with evidence)
- **kube-proxy**: disabled (`disable-kube-proxy`), healthz/metrics ports gone, `KUBE-SVC` iptables chains = 0 after reboot. Still fails.
- **NetworkPolicy**: deleted `monitoring-ingress` CiliumNetworkPolicy entirely → still fails; `hubble observe --verdict DROPPED` shows no drop for the flow. (Not our policies.)
- **Backend health**: Grafana `Running`; host→pod and pod→pod both OK.
- **IPv6**: Cilium is IPv4-only (`enable-ipv6: false`).
- **Envoy config**: `CiliumEnvoyConfig` backend + endpoint correct (`loki-stack-grafana:80` → `10.42.0.185:3000`).
- **Proxy return path**: ip rule + table 2004 (`local default dev lo`) correct.

## Fixes tried that did NOT work
- `bpf.hostLegacyRouting: true` (confirmed runtime `Host: Legacy`)
- `endpointRoutes.enabled: true`
- `bpf.masquerade: true`
- `gatewayAPI.hostNetwork: false` (only changes *listener* exposure; egress path is unchanged because cilium-envoy is still hostNetwork)
- **Cilium upgrade 1.17.4 → 1.19.5** (+ Gateway API CRDs v1.4.1), tested with the above workarounds AND clean defaults. Still `cx_connect_fail`.

## Decision
Use a **pod-based ingress (Envoy Gateway)** behind the node kernel `tailscale serve`. Controller→backend is ordinary pod-to-pod (proven working). Do **not** route in Tailscale — Tailscale serve is only the fast kernel entry hop; routing stays Gateway-API (Envoy Gateway reuses the `Gateway`/`HTTPRoute` manifests). Cilium stays the CNI with `kubeProxyReplacement`, `gatewayAPI.enabled: false`.

## To retry Cilium Gateway later
- Re-enable `gatewayAPI.enabled: true` in `kubernetes/infrastructure/cilium/base/helm-release.yaml` + the bootstrap template; add back the Gateway API CRDs install; point the `Gateway` `gatewayClassName` back to `cilium`.
- Re-test after a Cilium release that closes #33243/#30510 for tunnel/single-node, or on a multi-node cluster (envoy and backend on different nodes may avoid the co-located path).
