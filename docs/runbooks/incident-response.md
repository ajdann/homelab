# Incident response & disaster recovery runbook

Homelab-specific IR/DR runbook. Pairs with the security controls in [../security.md](../security.md) and the
hardening tracker in [../research/security-hardening.md](../research/security-hardening.md). Keep the
**Age key** and the **`secrets/kubeconfig-tailscale`** available offline — most recovery paths need them.

## Detection sources (where a signal shows up)

| Signal | Where |
|--------|-------|
| Runtime anomaly (shell in container, sensitive file read, unexpected exec) | **Falco** → Loki (`{rule=~".+"}`) + Falco dashboard |
| Malicious IP / brute force on the host | **CrowdSec** decisions → Loki (`{job="crowdsec"}`) + metrics dashboard |
| Public scan / port exposure | nftables backstop drop-rate alert + **External Port Scan** GitHub Action |
| API abuse / privilege change / secret access | **K8s audit log** → Loki (`{job="kubernetes-audit"} | json`) |
| Policy violation (privileged pod, bad registry, latest tag) | **Kyverno** + Policy Reporter |
| Ingress attack surface (4xx/401/403 spikes) | **Envoy access logs** → Loki + dashboard |
| Availability / cert expiry / firewall integrity | **PrometheusRule** `homelab-security-alerts` → Alertmanager UI |
| "Is anything broken right now" | `scripts/security-smoke-test.sh` (positive + guardrail checks) |

## Investigate a signal

Open **Security investigation** in private Grafana. Limit the UTC window to
a few minutes and filter by a pod name, IP, request ID or decoy session.
The filter searches the displayed fields only. Clear it between pivots.

- Start at the sensor. Match Suricata flow IDs within one sensor and period.
  Check the IPS action separately. A forwarded SYN, HTTP response and blocked
  packet describe different observations. Confirm the address at the trust
  boundary before considering a ban. A relay can hide the client.
- Use Envoy's upstream address to locate a Hubble endpoint at that time.
  Check the namespace and pod against Falco, then use the audit ID to inspect
  the API caller and response. IPs are reusable. Record unresolved links.
- A Cowrie session belongs to the isolated lab. Correlate only within that
  exercise. Stop the receiver on unexpected data and preserve the local log
  privately. Never copy credentials or commands into an issue.

Record UTC time, source, scoped identifiers and the decision before containment.
The dashboard limits lines per source. For missing data check the reader and
original source before declaring a quiet window. Confirm the timeline with
controlled events in the final exercise before relying on it.

## Incident response (NIST-style: detect → contain → eradicate → recover)

1. **Triage / scope.** Confirm the signal (Falco/CrowdSec/audit). Identify the workload, namespace, source IP,
   and whether it is host-level or in-cluster. Query the audit log for what the identity did:
   `{job="kubernetes-audit"} | json | user_username=~".*" | verb=~"create|delete|patch"`.
2. **Contain.**
   - Compromised **pod/workload**: `kubectl scale deploy/<x> --replicas=0` (or `cordon`+`delete pod`). Its
     effective ingress and egress must be checked against live policy and observed traffic.
   - Malicious **external IP**: CrowdSec auto-bans via the nftables bouncer; add a manual decision with
     `cscli decisions add --ip <ip> --duration 24h` on the node.
   - Compromised **namespace**: verify isolation, constrain affected workloads and review
     actual service account permissions and token mounts before restoring access.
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

### Prepare the off-node repository

The K3s installer uses embedded etcd on the first server. Local etcd snapshots
remain on the guest. The [opt-in backup playbook](../../infra/ansible/playbooks/k3s-backup.yaml)
takes a fresh etcd snapshot and sends it and the matching server token to an
encrypted Restic repository. The script checks for the embedded-etcd database
before taking a snapshot. Run this on the original first server only. See
[K3s backup and restore](https://docs.k3s.io/datastore/backup-restore).

Use a dedicated account on an SFTP server outside the K3s VM and its host disk.
Initialize the Restic repository with a separately generated password and retain
an offline copy for recovery. Follow the [Restic SFTP setup](https://restic.readthedocs.io/en/stable/030_preparing_a_new_repo.html).
Run the playbook first to install the service and create `/etc/homelab-k3s-backup`.
Create these files with owner root and mode `0600`:

| File | Contents |
| --- | --- |
| `repository` | `sftp:homelab-backup:/absolute/path/to/repository` |
| `password` | Restic repository password |
| `id_ed25519` | Dedicated SFTP writer key |
| `known_hosts` | SFTP server host key verified through a trusted channel |
| `ssh_config` | `Host homelab-backup` with the real `HostName` and SFTP `User` |

The service requires non-interactive SSH with host-key verification. Keep the
Age key and backup recovery credentials in a separate offline secret store.
Keep an off-node copy of the K3s config and note the K3s version and Git revision
for the restore. Selected PVCs need their own application-consistent backups.
The first rollout covers etcd and its token. Local-path files are outside it.

### Run and check a backup

Start `sudo systemctl start homelab-k3s-backup.service` on the selected host.
Inspect `sudo journalctl -u homelab-k3s-backup.service` and confirm a new
snapshot tagged `k3s-etcd` in the remote repository. The service writes
`/var/lib/homelab-k3s-backup/last-success` after a successful upload. Monitor
that timestamp after the first real run.

Once the manual run succeeds, rerun the playbook with
`-e '{"k3s_backup_timer_enabled":true}'` to schedule a daily backup at 03:15 UTC
with up to 15 minutes of jitter. Disable it with the same variable set to
`false`. Proposed retention is seven daily, four weekly and three monthly
snapshots. Preview retention with `restic forget --dry-run --tag k3s-etcd
--group-by host,tags --keep-daily 7 --keep-weekly 4 --keep-monthly 3` against
the configured repository. Schedule pruning only after a successful restore
drill. The service never prunes backups.

### Restore drill

1. Use a disposable target outside the live cluster with the same K3s version.
   Keep Flux credentials and live network paths disconnected until isolation is verified.
2. Run `restic check`, pick a snapshot tagged `k3s-etcd` and restore it into a
   root-only directory. Inspect the recovered paths and confirm it contains the
   etcd snapshot and its accompanying server token.
3. Follow the [K3s restore procedure](https://docs.k3s.io/cli/etcd-snapshot#restoring-snapshots)
   on the isolated target with the recovered token. Query a pre-created
   disposable ConfigMap and compare the bytes and checksum with the reference.
4. Record backup age, restore time and results in
   [#70](https://github.com/ajdann/homelab/issues/70). Exercise Age and selected
   PVC recovery separately before relying on this for whole-lab recovery.
