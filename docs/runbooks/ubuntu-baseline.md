# K3s host baseline

On the Ubuntu guest run `sudo bash /vagrant/scripts/host-baseline.sh`. Save the UTC timestamp, revision and status rows. Exit 1 means review requested. Exit 2 means the check lacks privileges. A missing service and an unreadable setting both require investigation.

Check local accounts and sudo membership against the operator list. Verify unattended upgrade history, reboot requirements and audit rotation separately. The timer shows scheduling only. Review SSH Match blocks using the effective Vagrant user and address. Record the owner and review date for a deliberate deviation.

Before changing SSH, keep a console and a second authenticated session available. Preserve the Vagrant key and forwarded SSH port. Validate the candidate config with sshd -t and test a new connection before closing the original. If access fails, restore the previous config from the console and reload ssh. Recheck the baseline after the next provision.

## Expected evidence

Run `python tests/host_baseline.py` with PyYAML on the checkout. Review per-inventory overrides separately.

| Area | Expected or proposed state | Evidence on guest |
| --- | --- | --- |
| SSH and users | Target key-only access, no direct root login. Vagrant still needs its provisioner key. | Check sshd -T for the actual connection context, approved account list and last account review. |
| Sudo | Approved operators only. Review Vagrant passwordless access as a local exception. | visudo -c plus review effective sudo grants for each account. |
| Updates | unattended_upgrades enabled, automatic reboot false. Kured owns the reboot window. | Inspect timer, last successful package run and reboot marker. |
| Clock | Synchronized UTC required for event ordering. | timedatectl NTPSynchronized and offset from the active time service. |
| K3s | k3s_server sets encryption and kernel protection. Target root-owned 0400 or 0600 kubeconfig. | Check encryption status, ownership and mode without displaying contents. |
| Audit | k3s_server limits rotation to 7 days, 3 backups, 50 MiB per file. | Inspect effective API arguments, rotation timestamps and available disk. |
| Firewall | host_firewall defaults enable backstop and retain TCP 22. | Check table, active interface and packet counters separately. |

Record only UTC, revision, control, expected state, observed status and remediation owner. Keep account identifiers private. A mismatch needs investigation before remediation.
