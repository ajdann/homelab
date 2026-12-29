#!/bin/sh
set -eu
umask 077
report=$(mktemp /var/log/homelab-lynis/report.XXXXXX)
trap 'rm -f -- "$report"' EXIT
if ! lynis audit system --cronjob --report-file "$report" >&2; then
    echo '{"source":"lynis","status":"failed"}'
    exit 1
fi
if ! summary=$(awk -F= '
  /^hardening_index=[0-9]+$/ {score=$2; seen++}
  /^warning\[\]=/ {warnings++}
  /^suggestion\[\]=/ {suggestions++}
  END {
    if (seen != 1 || score+0 > 100) {
      exit 1
    }
    printf "{\"source\":\"lynis\",\"status\":\"complete\",\"index\":%d,\"warnings\":%d,\"suggestions\":%d}\n", score, warnings, suggestions
  }
' "$report"); then
    echo 'Lynis report is unreadable or lacks a valid hardening index.' >&2
    echo '{"source":"lynis","status":"invalid_report"}'
    exit 1
fi
if ! mv -f -- "$report" /var/log/homelab-lynis/report.dat; then
    echo '{"source":"lynis","status":"failed"}'
    exit 1
fi
printf '%s\n' "$summary"
