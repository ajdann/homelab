# Backup and recovery

Target RPO 24 hours. Measure restore time before setting an RTO. The examples are inactive. Never test a restore over an existing data directory.

| Asset | Consistent export | Recovery dependency |
| --- | --- | --- |
| K3s | Identify the actual datastore first. Use an embedded etcd snapshot, an offline SQLite copy or a database-native external export as appropriate. | Matching server token, encryption configuration, K3s version and CA recovery material held separately |
| Workloads | Quiesce writers, export databases, snapshot matching PVC contents including media and Dex storage | Volume inventory, ownership, application versions and snapshot timestamp |
| GitOps | Record the approved Git revision and encrypted manifest versions | Separately protected Age recovery key and private repository access |

**Daily export.** Stage only approved consistent exports under /srv/homelab-export. Generate a nonempty manifest last with UTC snapshot time, revision, asset list and checksums. Publish the complete directory atomically. Freeze it until restic finishes. A recent manifest is a freshness check only.

**Off-node target.** Before enabling the example units, provision a dedicated unprivileged account and initialized encrypted restic repository on separate storage. Configure RESTIC_REPOSITORY for a private authenticated HTTPS rest-server in /etc/homelab-backup/remote.env. Use an append-only writer, verified TLS and a separately stored repository password. Restrict file access to the service and root. Confirm usable space, off-node location and read access to the approved export only. Test a manual backup before scheduling. Use separate maintenance credentials to retain 7 daily, 4 weekly and 3 monthly snapshots after a successful restore check.

**Drill.** CI runs `bash scripts/restore-drill.sh` against a new temporary local repository. It verifies a checksum after a second unsaved revision and reports seconds to check and restore. A successful CI drill says nothing about recoverability of real backups.

**Monthly restore.** On a disconnected target verify repository integrity, select a known snapshot, restore into an empty directory and compare every manifest checksum. Restore the matching datastore and volumes with reconciliation disabled. Verify application reads before reconnecting any services. Record UTC, snapshot age, elapsed recovery time, missing writes and sign-off. Destroy the disposable copy after review.

**Cockpit handoff.** The service emits homelab_backup_last_success_seconds in its private state directory. Configure a restricted node-exporter textfile path separately. Publish homelab_restore_last_success_seconds only after a verified off-node drill. Show unknown on missing metrics and alert after 26 hours or 35 days respectively. Never update the real restore metric from CI.

Disable the timer on errors. Preserve existing snapshots, resolve the export or transport failure and retry without pruning.
