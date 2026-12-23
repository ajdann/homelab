#!/usr/bin/env bash
# Run manually inside an approved Linux guest. Emit one CSV row per sample.
set -euo pipefail
case "${1:-}" in startup|steady|rollout) phase=$1 ;; *) exit 2 ;; esac
sample_cpu() {
  awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6; exit}' /proc/stat
}
read -r start idle_start < <(sample_cpu)
sleep 2
read -r end idle_end < <(sample_cpu)
((end > start))
busy=$((100 - 100 * (idle_end-idle_start) / (end-start)))
ram=$(awk '/^MemAvailable:/ {print int($2/1024)}' /proc/meminfo)
disk=$(df -Pm /var/lib | awk 'NR==2 {print $4}')
[[ $ram =~ ^[0-9]+$ && $disk =~ ^[0-9]+$ ]]
printf '%s,%s,%s,%s,%s\n' "$(date -u +%FT%TZ)" "$phase" "$busy" "$ram" "$disk"
