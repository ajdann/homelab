#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

scan() {
  local path=$1 framework=$2
  shift 2
  echo "Scanning $framework in $path"
  checkov -d "$path" --framework "$framework" --output json --soft-fail --skip-path '(^|/)[.]terraform(/|$)' "$@" > "$tmp/result.json"
  jq -c 'if type == "array" then map(.summary) else .summary end' "$tmp/result.json"
  # Some frameworks return an empty array when no policy applies.
  jq -e 'if type == "array" then . else [.] end |
    all(.[]; (.summary | type == "object") and .summary.parsing_errors == 0)' "$tmp/result.json" >/dev/null
}

summary() {
  jq -r --arg scope "$1" 'if type == "array" then . else [.] end |
    [$scope, (map(.summary.passed) | add // 0), (map(.summary.failed) | add // 0),
    (map(.summary.skipped) | add // 0)] | @tsv' "$tmp/result.json" | tee -a "$GITHUB_STEP_SUMMARY"
  jq -r 'if type == "array" then .[] else . end | .results.failed_checks[]? |
    [.check_id,.file_path,(.file_line_range[0] | tostring)] | @tsv' "$tmp/result.json"
}

mkdir "$tmp/fixture"
for value in true false; do
  cat > "$tmp/fixture/play.yml" <<YAML
- hosts: localhost
  tasks:
    - name: Fetch fixture
      ansible.builtin.get_url:
        url: https://example.invalid/file
        dest: /tmp/fixture
        validate_certs: $value
YAML
  scan "$tmp/fixture" ansible --check CKV_ANSIBLE_2
  echo "Verify CKV_ANSIBLE_2 with validate_certs=$value"
  field=failed_checks
  if [[ $value == true ]]; then field=passed_checks; fi
  jq -e --arg field "$field" 'any(.results[$field][]?; .check_id == "CKV_ANSIBLE_2")' "$tmp/result.json" >/dev/null
done

echo 'Checkov checks by scope (passed / advisory findings / skipped). Zero evaluated checks means no verified coverage.' >> "$GITHUB_STEP_SUMMARY"
for framework in terraform kubernetes ansible; do
  case "$framework" in
    terraform) dir=infra/terraform ;;
    kubernetes) dir=kubernetes ;;
    ansible) dir=infra/ansible ;;
  esac
  scan "$dir" "$framework"
  summary "$framework"
done
# The real Ansible tree must be recognized. Findings for this selected download rule block CI.
jq -e '(.summary.passed + .summary.failed > 0) and
  all(.results.failed_checks[]?; .check_id != "CKV_ANSIBLE_2")' "$tmp/result.json" >/dev/null
