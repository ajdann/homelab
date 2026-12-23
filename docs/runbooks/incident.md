# Incident triage

Run `python tests/incident/replay.py` locally. The receiver, heartbeats and operator actions are simulated. No outbound delivery occurs.

**Training case 01** · One workload event correlated by synthetic case ID. Audit at +0 s, Suricata +3 s, Falco alert +7 s, repeat suppressed +9 s, CrowdSec observation +10 s. Delivered at +15 s, acknowledged at +45 s, service restored at +180 s. Alert latency 7 s, receiver delay 8 s, human response 30 s. These are fixture expectations.

1. Confirm ingestion health first. If a heartbeat is missing, open a telemetry incident and mark the affected interval unknown. Preserve timestamps and assign an owner.
2. In Grafana Explore, select Loki and align UTC ranges for `{job="kubernetes-audit"}`, `{namespace="falco"}`, `{job="suricata"}` and `{job="crowdsec"}`. Correlate workload identity and time. A temporal match alone does not establish causality.
3. Group repeated alerts for the same rule and workload in the active case. Check delivery receipt, assign an incident owner and acknowledge. Escalate failed delivery via a separately tested contact.
4. Verify the change against the approved revision. Obtain approval before isolation or rollback. Confirm service recovery and source health before closing. Record UTC milestones, impact, action, residual gaps and follow-up. Exclude raw logs, tokens and identifiers.

For #69 compare the same window, labels, counts and peak memory before switching collectors. The synthetic case cannot certify real routing or contact delivery.
