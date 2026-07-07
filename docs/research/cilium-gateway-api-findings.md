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

## Coexistence experiment (2026-07-07)

Cilium Gateway now runs **alongside** Envoy Gateway (which stays the primary ingress), so the bug can be
re-investigated without touching production:

- `gatewayAPI.enabled: true` + `hostNetwork.enabled: true` on the cilium HelmRelease + bootstrap template.
- Experimental `Gateway` (`gatewayClassName: cilium`) on a **separate host port `:8443`** +
  `HTTPRoute` → Grafana: `kubernetes/infrastructure/cilium-gateway-experiment/`.
- Status: GatewayClass `cilium` Accepted; Gateway `Accepted=True, Programmed=False:AddressNotAssigned`
  (cosmetic under hostNetwork — envoy still listens); HTTPRoute Accepted + ResolvedRefs.

**Baseline re-confirmed on 1.19.5:** `curl -H 'Host: cilium-experiment.home.lab' http://127.0.0.1:8443/`
→ `503 upstream connect error ... connection timeout` (~5s). The co-located `cilium-envoy → backend` path
still fails. Envoy Gateway ingress was unaffected throughout (grafana/dex/homepage all served).

Gotcha: on a single node, `kubectl rollout restart` of cilium **deadlocks on hostPorts** (new operator/agent
`Pending: didn't have free ports` while the old pod is still `Terminating`). Force-delete the old pods to
release the ports: `kubectl -n kube-system delete pod <old-cilium/operator> --grace-period=0 --force`.

## Levers still untried (to actually fix it)
- **Cilium 1.18.x** — shown working for the Gateway datapath in #46447 (`1.18.* work`, `1.19.1-4 fail`,
  `1.19.5 work` for that case). ⚠️ This is a **downgrade** from 1.19.5 — risky (CRD/state schema); test on a
  throwaway cluster first, don't downgrade the live CNI casually.
- **#36004 environment fixes** — single-node case fixed via cgroup/`/lib/modules` access
  (`cgroup.autoMount.enabled=false`, `cgroup.hostRoot`, mount `/lib/modules`). Our node already had legacy
  routing fail, so this is a long shot but cheap to check.
- **Multi-node** — envoy and backend on different nodes avoids the co-located path entirely.

## To fully revert the experiment
Delete the `cilium-gateway-experiment` component + set `gatewayAPI.enabled: false` again.
