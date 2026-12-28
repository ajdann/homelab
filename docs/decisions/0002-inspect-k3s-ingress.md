# ADR 0002 - Inspect the K3s ingress relay inline

Proposed in [#112](https://github.com/ajdann/homelab/pull/112).

We want the IPS to see real application connections. A separate router could
isolate its failure, but it would need a new route and VM to inspect app traffic.
Queuing all packets on the K3s host would also affect control-plane access and
assume that Cilium forwards every relevant packet through the same hook.

Use an optional loopback relay before Envoy and queue only its TCP traffic.
Keep the existing host IDS. If the inline process stops, bypass the queue to
keep application ingress available. IPS inspection will stop during that gap.

This keeps management access off the inline path. The relay sees TLS metadata
and loopback addresses. Review TLS and source-IP visibility again before adding
public ingress. See [networking](../networking.md#optional-inline-suricata-on-the-k3s-host).
