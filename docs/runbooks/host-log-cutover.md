# Host log collection with Alloy

The monitoring stack deploys Alloy on Linux nodes. Alloy reads K3s API audit, CrowdSec engine, CrowdSec bouncer and Suricata EVE logs from the same paths that Promtail used. It writes to the existing in-cluster Loki service and preserves the four job labels and filename labels. Promtail still collects Kubernetes pod logs, including Falco.

Alloy runs with the host log access formerly used by Promtail. The mount is read-only. Alloy has no Kubernetes API token. Its only writable volume holds collected file positions on the node. A first run starts at the end of each file and subsequent restarts resume from saved positions when available.

At the first VM session, record the cutover time and retain the source files. Flux applies the Alloy and Promtail changes independently, so inspect that window for duplicates or gaps. In Grafana Explore, verify a recent event from each host job and check a Falco pod log separately. Rotate a disposable source or observe scheduled rotation, restart one Alloy pod and compare record counts and timestamps. Record peak memory before increasing the collection scope.

For rollback, revert this change to restore Promtail's host sources and remove the Alloy DaemonSet. Retain the Alloy position data and source files. Compare the handover interval in Loki to the source files before drawing conclusions from missing events.
