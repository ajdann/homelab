#!/bin/bash
set -euo pipefail
trap 'echo "{\"source\":\"github\",\"status\":\"unavailable\"}"' ERR

# Public metadata only. Never download or execute artifacts on the master.
api() {
    curl -q --fail --silent --show-error --max-time 15 --max-filesize 2097152 \
        "https://api.github.com/repos/ajdann/homelab/actions/$1"
}
latest() {
    api "workflows/$1.yml/runs?branch=dev&event=push&per_page=1" |
        jq -ce '.workflow_runs[0] | select(.head_branch=="dev" and .event=="push") |
          {id,head_sha,status,conclusion,created_at,run_attempt} |
          select((.id|type)=="number" and (.run_attempt|type)=="number" and (.head_sha|test("^[a-f0-9]{40}$")))'
}
run=$(latest security-checks)
id=$(jq -r .id <<< "$run")
attempt=$(jq -r .run_attempt <<< "$run")
jobs=$(api "runs/$id/attempts/$attempt/jobs?per_page=100" | jq -ce '
    select(.total_count==(.jobs|length)) |
    [.jobs[] | {key:(.name|split(" / ")[0]),value:(.conclusion // .status)}] |
    from_entries | {bandit:."python-sast",sca:."ansible-sca",checkov,trivy:.scan,
        kubesec,homepage:."homepage-image",dex:."dex-image",gate:."Security checks gate"}')
artifacts=$(api "runs/$id/artifacts?per_page=100" | jq -ce '
    select(.total_count==(.artifacts|length)) |
    [.artifacts[] | select(.expired==false and (.name=="homepage-image-security" or .name=="dex-image-security")) | .name]')
leaks=$(latest gitleaks)
jq -cn --argjson run "$run" --argjson jobs "$jobs" --argjson artifacts "$artifacts" --argjson leaks "$leaks" '
    {source:"github",run:$run.id,attempt:$run.run_attempt,sha:$run.head_sha,started:$run.created_at,
     status:($run.conclusion // $run.status),checks:$jobs,
     gitleaks:(if $leaks.head_sha==$run.head_sha then ($leaks.conclusion // $leaks.status) else "different_revision" end),
     image_artifacts:$artifacts}'
