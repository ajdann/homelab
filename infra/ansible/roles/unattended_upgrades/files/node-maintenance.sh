#!/bin/bash
# Snapshot local package metadata and the existing off-node backup completion marker.
set -eu
export LC_ALL=C
updates=unknown
security=unknown
if counts=$(/usr/lib/update-notifier/apt-check 2>&1) && [[ $counts =~ ^([0-9]+)\;([0-9]+)$ ]]; then
    updates=${BASH_REMATCH[1]}
    security=${BASH_REMATCH[2]}
fi

reboot=no
if [[ -e /run/reboot-required ]]; then reboot=yes; fi
ntp=$(timedatectl show --property=NTPSynchronized --value || true)
case "$ntp" in yes|no) ;; *) ntp=unknown ;; esac
backup=$(systemctl show homelab-k3s-backup.timer --property=ActiveState --value || true)
load=$(systemctl show homelab-k3s-backup.timer --property=LoadState --value || true)
case "$load" in
    not-found) backup=absent ;;
    loaded) case "$backup" in active|inactive|failed) ;; *) backup=unknown ;; esac ;;
    *) backup=unknown ;;
esac
last_backup=unknown
marker=/var/lib/homelab-k3s-backup/last-success
if [[ -f $marker ]] && read -r stamp < "$marker" && [[ $stamp =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]; then
    last_backup=$stamp
fi
printf '{"updates":"%s","security":"%s","reboot":"%s","ntp":"%s","backup":"%s","last_backup":"%s"}\n' \
    "$updates" "$security" "$reboot" "$ntp" "$backup" "$last_backup"
