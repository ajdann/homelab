# ADR 0003 - Keep the Cowrie decoy in a disposable VM

Proposed. See [#67](https://github.com/ajdann/homelab/issues/67).

The lab needs a source of SSH honeypot events without giving the decoy a path
to the real cluster. A container inside K3s would share the cluster runtime
and network. A dedicated VM adds a guest to maintain and allows the hypervisor
to remove NAT and keep the decoy off the cluster network during exercises.

Use Cowrie's emulated shell on a disposable Ubuntu VM. After building, remove
the NAT adapter and attach only the internal lab segment. Use the VirtualBox
console for administration. Start with local, synthetic events. Any later export
needs a separate, restricted telemetry boundary and an approved field allowlist.

The private profile costs 1 vCPU and 1 GiB of RAM. It needs a separate test guest
and live isolation checks before use. See the [lab procedure](../networking.md#isolated-cowrie-honeypot).

## Optional session export for the local exercise

Proposed 2026-12-28. The isolated lab needs a live feed without another
network route or a second receiver VM. Use [a virtual serial port](https://docs.oracle.com/en/virtualization/virtualbox/7.1/user/vboxmanage.html)
to a dedicated, current-user Windows pipe. The host receiver reads only and
reconstructs a fixed event schema. The underlying serial link is bidirectional.
This is a software trust boundary, not hardware isolation.

Treat all frames as untrusted. The host hashes bounded session IDs, restricts
event types and limits writes. Session timing and identifiers remain a possible
covert channel. Keep the receiver unprivileged, use disposable synthetic clients
and stop on unexpected data. A compromised guest could still send arbitrary bytes
to the virtual UART. A public deployment needs a separate receiver outside the
operator workstation and a new exposure review.
