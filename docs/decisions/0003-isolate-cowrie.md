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
