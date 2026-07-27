# Incident response & disaster recovery runbook

Homelab-specific IR/DR runbook. Pairs with the security controls in [../security.md](../security.md) and the
hardening tracker in [../research/security-hardening.md](../research/security-hardening.md). Keep the
**Age key** and the **`secrets/kubeconfig-tailscale`** available offline — most recovery paths need them.

## Detection sources (where a signal shows up)

| Signal | Where |
|--------|-------|
| Runtime anomaly (shell in container, sensitive file read, unexpected exec) | **Falco** → Loki (`{job=~".*falco.*"}`) + Falco dashboard |
| Malicious IP / brute force on the host | **CrowdSec** decisions → Loki (`{job="crowdsec"}`) + metrics dashboard |
| Public scan / port exposure | nftables backstop drop-rate alert + **External Port Scan** GitHub Action |
| API abuse / privilege change / secret access | **K8s audit log** → Loki (`{job="kubernetes-audit"} | json`) |
| Policy violation (privileged pod, bad registry, latest tag) | **Kyverno** + Policy Reporter |
| Ingress attack surface (4xx/401/403 spikes) | **Envoy access logs** → Loki + dashboard |
| Availability / cert expiry / firewall integrity | **PrometheusRule** `homelab-security-alerts` → Alertmanager UI |
| "Is anything broken right now" | `scripts/security-smoke-test.sh` (positive + guardrail checks) |

## Incident response (NIST-style: detect → contain → eradicate → recover)

1. **Triage / scope.** Confirm the signal (Falco/CrowdSec/audit). Identify the workload, namespace, source IP,
   and whether it is host-level or in-cluster. Query the audit log for what the identity did:
   `{job="kubernetes-audit"} | json | user_username=~".*" | verb=~"create|delete|patch"`.
2. **Contain.**
   - Compromised **pod/workload**: `kubectl scale deploy/<x> --replicas=0` (or `cordon`+`delete pod`). Its
     egress is already default-deny (no C2) and it can't reach other namespaces (default-deny ingress).
   - Malicious **external IP**: CrowdSec auto-bans via the nftables bouncer; add a manual decision with
     `cscli decisions add --ip <ip> --duration 24h` on the node.
   - Compromised **namespace**: it is already egress/ingress default-denied; tighten further by scaling it to
     zero. A stolen SA token is limited by minimal RBAC + `automountServiceAccountToken: false` where set.
   - **Node / host** compromise: isolate via the provider console; the nftables backstop already blocks all
     non-SSH/Tailscale public ingress.
3. **Eradicate.** Remove the malicious workload (GitOps: revert the offending commit; Flux re-reconciles the
   known-good state). Rotate any exposed credentials (see secret rotation runbook in security-hardening.md).
4. **Recover.** Re-enable scaled-down workloads; confirm with the smoke-test harness (13/13) and dashboards.
5. **Post-incident.** Capture the audit-log + Falco/CrowdSec timeline; add a new negative check to the harness
   and (if applicable) a Kyverno policy / NetworkPolicy so the same class of attack is blocked next time.

## Break-glass access

- **Lost OIDC / Dex down:** cluster access does not depend on Dex — use `secrets/kubeconfig-tailscale`
  (`make kubeconfig-tailscale` to regenerate) over the tailnet.
- **Tailnet down:** recover via the provider console (SSH is allowed on the public NIC), then use the
  node-local `/etc/rancher/k3s/k3s.yaml`.
- **A NetworkPolicy locked something out:** `kubectl delete cnp <name> -n <ns>` (independent of Flux); pair
  with `flux suspend` before correcting git.

## Backup & disaster recovery

**What is already protected**

- **All cluster configuration** is in git (GitOps) — re-appliable by Flux onto a fresh cluster.
- **Secrets** are SOPS/Age-encrypted in git *and* encrypted at rest in etcd (`secrets-encryption`).
- **etcd** is snapshotted automatically by k3s (embedded etcd): **every 12h, retain 5**, at
  `/var/lib/rancher/k3s/server/db/snapshots/`. Verify: `k3s etcd-snapshot list`.

**Gaps / recommended next steps (need a decision or credentials)**

- **Off-node snapshot copies:** the etcd snapshots live on the same node. For true DR, push them off-node —
  set k3s `etcd-s3` options (`etcd-s3`, `etcd-s3-endpoint`, `etcd-s3-bucket`, access keys) in the hardening
  drop-in, or add a systemd timer that `rsync`s `db/snapshots/` to a remote/S3. Needs an S3/remote target.
- **PVC data** (Grafana edits, Loki/Tempo/Prometheus history, dex sqlite): stored on `local-path`
  (`/var/lib/rancher/k3s/storage`). GitOps does not recreate this data. Back it up (restic/rsync of that
  path, or Velero with a remote store) if history matters; otherwise it is acceptably disposable for a homelab.

**Restore procedure (node/cluster loss)**

1. Rebuild the node/cluster with the etcd snapshot:
   `k3s server --cluster-reset --cluster-reset-restore-path=/var/lib/rancher/k3s/server/db/snapshots/<snap>`
   (or re-provision via `make remote-cluster` then restore). Requires the snapshot file (keep an off-node copy).
2. Ensure the **`sops-age`** Secret (Age key) is present so Flux can decrypt secrets.
3. Flux reconciles from git → the entire platform is restored to the committed state.
4. Restore any PVC data from backup if it was being backed up.
5. Run `scripts/security-smoke-test.sh` — expect 13/13.
