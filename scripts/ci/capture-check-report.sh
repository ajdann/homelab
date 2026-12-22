#!/usr/bin/env bash
set -euo pipefail

report=$(mktemp)
trap 'rm -f "$report"' EXIT

status=0
GITHUB_STEP_SUMMARY="$report" "$@" || status=$?
if [[ -s $report ]]; then
  cat "$report" >> "$GITHUB_STEP_SUMMARY"
  printf 'summary=%s\n' "$(head -c 6000 "$report" | base64 -w 0)" >> "$GITHUB_OUTPUT"
fi
exit "$status"
