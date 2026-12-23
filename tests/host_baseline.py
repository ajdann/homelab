"""Static defaults only. Inventory overrides and the guest need separate checks."""
from pathlib import Path

import yaml


def role(file):
    return yaml.safe_load((Path("infra/ansible/roles") / file).read_bytes())


def verify(condition, message):
    if not condition:
        raise SystemExit(message)


updates = role("unattended_upgrades/defaults/main.yaml")
verify(updates["unattended_upgrades_enable"] is True and
       updates["unattended_upgrades_auto_reboot"] is False, "Review patch and reboot ownership")
firewall = role("host_firewall/defaults/main.yaml")
verify(firewall["host_firewall_enable"] is True and 22 in firewall["host_firewall_allow_tcp"],
       "Review firewall or management SSH")
hardening = role("k3s_server/files/config.d-hardening.yaml")
verify(hardening["secrets-encryption"] is True and hardening["protect-kernel-defaults"] is True,
       "Review datastore and kernel settings")
for name, value in {"path": "/var/log/kubernetes/audit.log", "maxage": 7, "maxbackup": 3,
                    "maxsize": 50}.items():
    options = [s for s in hardening["kube-apiserver-arg"] if s.startswith(f"audit-log-{name}=")]
    verify(options == [f"audit-log-{name}={value}"], f"Review audit-log-{name}")
print("Host role defaults match baseline")
