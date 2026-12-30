# Security Cockpit telemetry

| Signal | Owner and cadence | Evidence |
| --- | --- | --- |
| Posture collector | Platform, every 15 minutes | Last successful CronJob timestamp from kube-state-metrics. Red after 35 minutes. Missing series means unknown. |
| nftables and CrowdSec | Host, Prometheus scrape | Exporter and engine reachability. Verify decisions against counters separately. |
| Cilium and gateway | Network, scrape and request logs | Verdict rates and request errors. Confirm the source is reporting before interpreting silence. |
| Falco and audit | Security, event driven | Compare last known events with the collector's ingestion health and logs. |

On missing data, verify the CronJob is enabled, check its last successful run and look for the matching END POSTURE line in Loki. Check collector errors and ingestion lag before changing policy. Record the time, dashboard UID and deployed revision. Mark deliberately suspended sources in the deployment record.

Offline examples at 12:00 UTC — last success at 11:45 gives 900 s, 11:25 gives 2100 s (stale), absent series gives Unknown. During #68 confirm the metric is exposed, temporarily use a historical range to inspect a gap and restore the time picker.

### Synthetic snapshot · 2026-12-23

At 12:00 UTC a suspended CronJob reads Suspended even if its last successful run was fresh. Confirm suspension was intentional against the approved revision. Unknown means no usable timestamp. Check the collector and kube-state-metrics before interpreting it. Change the 2100-second panel threshold and corresponding test together when the schedule changes.

Run `python tests/cockpit.py --promql` with promtool installed. The test evaluates the dashboard query over four synthetic time series scenarios. Revert the dashboard change through Git if the panel or links regress.

## Grafana detections

Open **Alerting → Alert rules → Security signals**. The private Grafana
evaluator queries Loki once a minute. These rules use one alert instance
per category. No notification channel or automatic blocking is added.
Check existing Grafana routes before activation. Prometheus Alertmanager
and its firing count are separate.

| Signal | First decision |
| --- | --- |
| No populated policy summary for 40 minutes plus 5 minutes pending | Check the report API and collector Job before investigating Alloy. Resume only after a new nonempty snapshot. |
| Critical or higher Falco event | Identify the workload and preserve the matching audit IDs before containment. |
| Inline IPS blocked alert | Confirm the sensor and action, then check the upstream service for impact. Never ban the relay as a client. |
| Cowrie connection | Match the session to a scheduled private exercise. Stop the guest and receiver if contact was unexpected. |

The three event rules look back five minutes. Several events can keep one
alert open. Quiet sources give no assurance of ingestion. Treat query errors
as loss of visibility. Use [incident response](incident-response.md) for
containment. During the final exercise check firing, grouping and recovery
against original timestamps. For rollback, provision `deleteRules` entries
for the four UIDs in the same Grafana alerting file instead of the group.
Confirm removal before reverting the file. Removing a file alone can leave
persisted rules behind.

## Alertmanager

The internal Alertmanager shows SecurityPostureCollectorStale after the last success has been older than 35 minutes for another five minutes. It shows SecurityPostureCollectorUnknown after 35 minutes without a usable success timestamp. A reported suspension suppresses both. After recovery verify a new success timestamp and a new Loki snapshot. Alert delivery uses the existing internal view and receiver configuration.

## Missing Ubuntu maintenance status

When Ubuntu automatic updates are enabled, expect an hourly
`{job="node-maintenance"}` record. Alloy may skip the first entry if it
starts after the timer. After two hours without a sample, check
`systemctl status homelab-maintenance.timer homelab-maintenance.service`
and the last line of `/var/log/homelab-maintenance/status.log` before checking
Alloy. An absent timer is expected if the Ubuntu update role was disabled
at install. The update counts reflect local APT metadata. Verify list freshness
and the last unattended upgrade before drawing conclusions.

Compare reboot and time synchronization fields with `/run/reboot-required`
and `timedatectl`. The backup fields show the optional timer state and last
local Restic success marker. Verify the remote snapshot separately and
rehearse a restore before relying on it. To roll back reporting, disable
`homelab-maintenance.timer` with `systemctl disable --now` and revert the
role and Alloy target. Leave scheduled updates and backups intact.
