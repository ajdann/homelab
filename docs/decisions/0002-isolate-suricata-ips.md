# ADR 0002 - Keep inline Suricata off the K3s management path

Proposed. See [#99](https://github.com/ajdann/homelab/issues/99).

Putting the existing sensor inline would reuse a VM, but an IPS rule or queue
failure could cut off the traffic needed to manage the cluster and investigate
the outage.

Keep the existing host sensor in IDS mode. Route a separate test client and
server through an optional VirtualBox VM. Its NFQUEUE path fails closed so a
stopped process cannot silently pass traffic as if inspection were active.

This adds a VM and limits the first exercise to a small HTTP path. The exercise
can show inline blocking without making admin connectivity depend on Suricata.
See the [packet path and activation conditions](../networking.md#isolated-suricata-ips).
