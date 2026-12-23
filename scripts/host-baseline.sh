#!/usr/bin/env bash
# Run as root on the Ubuntu guest. No configuration changes.
set -uo pipefail
exit_code=0
record() {
  printf '%s\t%s\n' "$1" "$2"
  if [[ $2 != ok ]]; then exit_code=1; fi
}
check() {
  local name=$1
  shift
  if ! command -v "$1" >/dev/null; then
    record "$name" unknown
  elif "$@" >/dev/null 2>&1; then
    record "$name" ok
  else
    record "$name" review
  fi
}

if (( EUID != 0 )); then echo 'Run on the guest as root.' >&2; exit 2; fi
date -u +%FT%TZ
if config=$(sshd -T 2>/dev/null); then
  for setting in 'permitrootlogin no' 'passwordauthentication no' 'pubkeyauthentication yes'; do
    check "${setting%% *}" grep -Fx "$setting" <<< "$config"
  done
else
  record sshd unknown
fi
check sudoers visudo -c
check updates systemctl is-active apt-daily-upgrade.timer
check reboot test ! -e /var/run/reboot-required
check firewall nft list table inet homelab_backstop
check time-sync grep -Fx yes <<< "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)"
check audit-log test -s /var/log/kubernetes/audit.log
if mode=$(stat -c '%u:%a' /etc/rancher/k3s/k3s.yaml 2>/dev/null); then
  check kubeconfig grep -Ex '0:(400|600)' <<< "$mode"
else
  record kubeconfig unknown
fi
exit "$exit_code"
