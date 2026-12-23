# Promtail to Alloy

Keep Promtail active. This first slice moves **host files only**. Falco stdout and other pod logs still require the Kubernetes discovery pipeline. Never point both agents at the same production stream.

| Source | Selector | Synthetic example |
| --- | --- | --- |
| K3s audit | `{job="kubernetes-audit"}` | verb=list, stage=ResponseComplete |
| Suricata | `{job="suricata"}` | event_type=stats |
| CrowdSec | `{job="crowdsec"}` | decision count=0 |
| Bouncer | `{job="crowdsec-firewall-bouncer"}` | sync ok |
| Falco pod | `{namespace="falco"}` | priority=Notice |

1. Run `python tests/log_sources.py` with PyYAML. CI also validates Alloy syntax. Mount only approved host log locations read-only under /var/log/host, including rotation files. Restrict access to audit data. Persist positions separately on a writable volume. Limit receiver egress and configure LOKI_PUSH_URL privately for a disposable Loki endpoint.
2. Start with the current collector budget of 200m CPU and 128 MiB memory as a test ceiling. Record idle and peak CPU, RSS, throttling, write retries and dropped lines. Compare matching windows and the configured Loki 72h retention. Confirm compaction and effective deletion separately.
3. Start the isolated reader first. Tail-from-end skips historical bytes when positions are absent. Append unique synthetic markers to disposable copies. Compare counts per marker, job and filename after rotation and restart. Verify dashboard selectors and time ordering. Retain only redacted fields and UTC times.
4. Simulate one lost input on copies. Compare last successful read, writer errors and a periodic independent source marker. Mark missing heartbeat unknown after two missed intervals. A quiet alert stream alone is inconclusive.
5. Require label parity, no duplicate or lost markers, adequate headroom and an agreed cutover timestamp before switching the four host jobs. Preserve Promtail positions. Reconcile the handoff window from retained files. If gaps appear, stop Alloy before restoring Promtail host targets and verify counts again.

Retire Promtail only after separate pod discovery, CRI parsing, relabeling, Falco delivery and resource parity tests. No runtime evidence collected.
