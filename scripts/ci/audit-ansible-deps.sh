#!/usr/bin/env bash
set -euo pipefail

report=$(mktemp)
trap 'rm -f "$report"' EXIT

status=0
"${1:-pip-audit}" --require-hashes --disable-pip --progress-spinner off \
  -r infra/ansible/requirements.txt --format json --output "$report" || status=$?

# Exit 1 also represents known vulnerabilities. Require a usable, complete
# report and at least one finding before treating that status as findings.
[[ $status -le 1 ]]
jq -e --argjson status "$status" '
  .dependencies | type == "array" and length > 0 and
  all(.[]; (.skip_reason | not) and (.vulns | type == "array")) and
  (any(.[]; .vulns | length > 0) == ($status == 1))
' "$report" >/dev/null

findings=$(jq --slurpfile exceptions infra/ansible/pip-audit-exceptions.json '
  (now | strftime("%Y-%m-%d")) as $today |
  [.dependencies[] as $dep | $dep.vulns[] as $vuln |
    {package: $dep.name, version: $dep.version, id: $vuln.id,
     exception: (first($exceptions[0][] | select(
       .package == $dep.name and .version == $dep.version and .id == $vuln.id
       and .expires > $today
     )) // null)}] | unique_by([.package, .version, .id])
' "$report")

{
  echo '## Ansible Python dependency audit'
  echo
  jq -r '(.dependencies | length | tostring) + " pinned packages audited."' "$report"
  jq -r '.[] | "- " + .package + " " + .version + " · " + .id + " · " +
    (if .exception then "exception until " + .exception.expires else "blocks CI" end)' <<< "$findings"
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

jq -e 'all(.[]; .exception != null)' <<< "$findings" >/dev/null
