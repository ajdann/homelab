# Homelab · DevSecOps walkthrough

**Private review draft.** Read this page offline. No cluster, cloud account or credentials are required. The diagram shows intended relationships. The examples below are synthetic and independent of live infrastructure.

```mermaid
flowchart TB
  Change[Issue and pull request] --> Checks[CI and human review]
  Checks --> Dev[Approved dev revision]
  Dev --> Flux[Flux reconciliation]
  Host[Ubuntu and K3s via Ansible] --> Flux
  Flux --> Controls[Cilium policies and Kyverno admission]
  Client[Private tailnet] --> Gateway[Envoy Gateway]
  Gateway --> Dex[Dex identity]
  Gateway --> Apps[Workloads]
  Controls --> Apps
  Host --> Events[Audit and host events]
  Apps --> Runtime[Falco]
  Events --> Logs[Loki]
  Runtime --> Logs
  Metrics[Prometheus] --> View[Grafana]
  Logs --> View
  View --> Case[Operator investigation]
  Export[Consistent data export] -. proposed .-> Backup[Encrypted off-node copy]
  Backup -. drill .-> Restore[Isolated recovery]
```

## Follow one change

1. **Request.** An operator proposes tightening Pod admission. The issue identifies the affected workload, expected rejection and recovery path. The draft PR includes the diff, a positive example, a negative example and rollback instructions. Inspect the individual check results and advisory reports before promotion.
2. **Control.** A synthetic Pod with explicit non-root identity, default seccomp, dropped capabilities and no privilege request passes the three rules under test. Changing just the privileged flag triggers rejection in a normal namespace. Document any namespace exception separately. Admission tests alone cannot prove the live webhook is reachable.
3. **Investigation.** In a separate simulated incident, an audit observation at +0 s is followed by an alert at +7 s. One duplicate is suppressed. Delivery takes 8 s and acknowledgement another 30 s. Service recovers at +180 s. Check source health before interpreting a quiet dashboard. No real message was sent.
4. **Recovery.** Back up synthetic revision 1, change the local copy to revision 2, restore to an empty target and compare SHA-256 against revision 1. One post-snapshot change is outside the recovery point. Measure elapsed time separately on representative data.

## Evidence to collect before release

| Claim | Evidence to retain | Limitation |
| --- | --- | --- |
| Reviewed revision | Approved commit and required checks for that exact commit | A successful advisory job can still contain findings |
| Enforcement | Admission result, redacted audit excerpt and exception inventory | Test fixtures cover selected cases |
| Detection | UTC timeline and receiver acknowledgement | Simulated delivery cannot verify a real contact |
| Recoverability | Snapshot age, integrity result and recovery time | A CI drill covers disposable data only |

Use the [release checklist](release.md) before sharing any copy.
