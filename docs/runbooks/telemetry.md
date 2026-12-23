# Security Cockpit telemetry

| Signal | Owner and cadence | Evidence |
| --- | --- | --- |
| Posture collector | Platform, every 15 minutes | Last successful CronJob timestamp from kube-state-metrics. Red after 35 minutes. Missing series means unknown. |
| nftables and CrowdSec | Host, Prometheus scrape | Exporter and engine reachability. Verify decisions against counters separately. |
| Cilium and gateway | Network, scrape and request logs | Verdict rates and request errors. Confirm the source is reporting before interpreting silence. |
| Falco and audit | Security, event driven | Compare last known events with the collector's ingestion health and logs. |

On missing data, verify the CronJob is enabled, check its last successful run and look for the matching END POSTURE line in Loki. Check collector errors and ingestion lag before changing policy. Record the time, dashboard UID and deployed revision. Mark deliberately suspended sources in the deployment record.

Offline examples at 12:00 UTC — last success at 11:45 gives 900 s, 11:25 gives 2100 s (stale), absent series gives Unknown. During #68 confirm the metric is exposed, temporarily use a historical range to inspect a gap and restore the time picker.
