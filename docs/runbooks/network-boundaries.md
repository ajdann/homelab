# Network boundaries

| Flow | Expected path and control | First live evidence |
| --- | --- | --- |
| Management | Default-route NIC → TCP 22 / UDP 41641 only for new public service traffic. Ansible nftables backstop plus Cilium host ingress. Tailnet access also needs ACLs. | Confirm actual NIC, inventory overrides and SSH from the management console. Record nft counter deltas. |
| Application ingress | Authorized tailnet client → Tailscale Serve → local Envoy HTTPS 443 → HTTPRoute → Dex TCP 5556. Loopback can bypass host policy. | Match gateway request time to a Hubble verdict and backend response. |
| Workloads | Dex ingress permits Envoy, monitoring, blackbox namespaces and host, remote-node, kube-apiserver identities. | Confirm an allowed discovery probe and a denied request from a dedicated test namespace. |
| DNS | Dex → kube-system CoreDNS UDP/TCP 53. Dex also allows same-namespace traffic. | Check resolver success and the selected endpoint labels. |
| Telemetry | Host log files → read-only Promtail mount → Loki in monitoring. Grafana reads Loki. | Correlate one redacted record with an ingestion timestamp and policy verdict. |
| Storage | Dex SQLite → mounted PVC. Filesystem access depends on volume ownership and pod identity. | Check PV type, mount permissions and reclaim policy. Cilium cannot enforce local file access. |

Run `python tests/network_boundaries.py` with PyYAML and Kustomize. This checks selected rendered rules and role defaults only. Verify effective policy across all matching rules, including additional allows. Host egress remains open.

Suricata IDS reports observations. A CrowdSec decision records intent. Confirm enforcement separately using bouncer health, the installed rule and a corresponding counter delta for an approved test. Defer inline IPS until routing, resource cost and a console recovery test are documented.

Before a change retain console access, the prior revision and a second management session. If SSH, DNS or login regresses, stop the rollout. Restore the prior approved nftables role from the console and revert the affected GitOps revision. Confirm Flux recovery, DNS, SSH and login before retrying.
