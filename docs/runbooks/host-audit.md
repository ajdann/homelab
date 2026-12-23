# Ubuntu host audit

The K3s server playbook installs Lynis and enables auditd on Ubuntu. Lynis runs on demand after provisioning. auditd records changes to SSH, sudo and local account files, including the identity that initiated an action when available.

1. Run `sudo lynis audit system` on the guest. Record the package version and UTC time. Keep the raw log and report on the host. File individual remediation issues with redacted findings, then rerun Lynis after applying the corresponding Ansible change.
2. Inspect `sudo auditctl -l` for the three homelab rule keys. On the disposable guest, create and remove an inert file under /etc/ssh after provisioning and confirm auditd records both operations with `sudo ausearch -k homelab_ssh_config -i`. Save event IDs and timestamps without account names or command arguments.
3. Review auditd disk usage and the existing rotation settings before sending any host audit records to a central service.

For rollback, remove the host_audit role from the provisioning playbook and remove only /etc/audit/rules.d/40-homelab-access.rules on the guest. Reload with `sudo augenrules --load` and preserve existing audit logs. If the kernel audit rules are locked, plan a reboot to apply the updated file set.
