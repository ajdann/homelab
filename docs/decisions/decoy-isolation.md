# ADR · Isolated decoy lab

**Proposed · NO-GO for deployment** · Owner: lab operator · #67

A decoy must remain disposable even if all of its contents become untrusted. Use a dedicated low-interaction VM on a private virtual switch. Keep the Grafana stack and management plane outside the experiment.

```mermaid
flowchart LR
  S[Synthetic fixture] --> D[Disposable guest]
  D -->|One authenticated event stream| B[External deny by default filter]
  B -->|Single fixed destination| R[Isolated receiver]
  R -->|Validated aggregate only| C[Offline case and dashboard preview]
```

No bridged, NAT, host-only or secondary adapter. No shared folders, clipboard, guest integrations, real credentials or persistent disks. Deny access in both directions to the host, management, LAN, K3s, storage, tailnet and internet. Enforce outside the guest. No DNS or generic outbound route. Receiver has no onward route, forwarding or management trust. Use disposable lab-only identities. Never connect this receiver to production Loki.

Only a fixed receiver address and TLS listener may accept events. Limit to one message per second, 1 KiB per message and a bounded 10 MiB queue. Drop excess with a counter. Accept only a time bucket, event class and bounded count. Reject additional fields. Keep summaries for 24 hours. Export only reviewed aggregates through an offline transfer.

## Decision record

| Gate | Required evidence | Current |
| --- | --- | --- |
| Capacity | #68 peak load plus guest and receiver caps, disk quota and host reserve recorded | Pending |
| Isolation | Review switch and external filter policies, prove each forbidden route unavailable with the guest disconnected from real services | Pending |
| Receiver | Verify single permitted flow, invalid records discarded, queue saturation and retention | Pending |
| Recovery | Demonstrate emergency disconnect and clean rebuild | Pending |

Record UTC, image digest, enforced limits, test evidence, reviewer and decision. Any missing gate keeps the lab off. A later owner decision is required to enable it.

On unexpected connectivity, disconnect the virtual switch first, power down both guests, retain only reviewed incident metadata, invalidate disposable identities and discard differencing disks. Rebuild from verified clean images and repeat all gates.

## Synthetic preview

Run `python examples/decoy/preview.py` to print a local case record and HTML summary. This models the receiver output without network access. Grafana ingestion remains unverified.
