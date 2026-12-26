# ADR 0001 - Run Wazuh on a separate VM

Accepted 2026-12-26 in [#107](https://github.com/ajdann/homelab/pull/107). Runtime verification remains open in [#97](https://github.com/ajdann/homelab/issues/97).

## Why separate it?

The lab needs everyday log search even when the SIEM is off. Running Wazuh in K3s
would reuse Flux and cluster storage, but the indexer would compete with workloads
for memory and disk I/O. Rebuilding the cluster could also interrupt access to
the events needed to investigate it.

## Decision

Keep Alloy and Loki in K3s. Put the Wazuh manager, indexer and dashboard on one
optional VM, disabled by default. The agent on the K3s host reads Suricata EVE
directly and sends events over the private network.

## Consequences

We can rebuild K3s without recreating the Wazuh disk. We also have another OS
to patch and an agent to enroll. Both VMs share one physical host, so losing
that host can still take out both copies of an event. While Wazuh is off,
do not count on SIEM detection or complete replay.

Revisit placement if continuous detection becomes a requirement or the
[VM allocation](../../infra/vagrant/wazuh/README.md) leaves too little headroom for K3s.
