# Kured admission scope

The baseline and privileged rules skip Pods in the entire kured namespace. A skip does not produce a failed rule. The separate host-security-workloads PolicyException also covers all three rules, including security context. This is namespace-wide and has no automatic expiry. See [offline tests](../../../../../tests/admission/README.md) for scope and evidence.

## Host OS (Ansible)

The `unattended_upgrades` role on `k8s-server.yaml` installs security updates and sets
`Unattended-Upgrade::Automatic-Reboot "false"` so **`/var/run/reboot-required`** is created
for Kured to handle reboots in the Helm-configured window (03:00–05:00 UTC).
