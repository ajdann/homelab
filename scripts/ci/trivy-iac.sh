#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

scan() {
  trivy config --skip-check-update --skip-dirs '**/.terraform' --include-non-failures \
    --format json --output "$tmp/result.json" "$1"
  jq -e '.SchemaVersion and ((.Results // []) | type == "array")' "$tmp/result.json" >/dev/null
}

mkdir "$tmp/fixture" "$tmp/render"
for value in false true; do
  cat > "$tmp/fixture/pod.yaml" <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: policy-fixture
spec:
  containers:
    - name: demo
      image: example.invalid/demo:1
      securityContext:
        privileged: $value
YAML
  scan "$tmp/fixture"
  status=PASS
  if [[ $value == true ]]; then status=FAIL; fi
  jq -e --arg status "$status" 'any(.Results[]?.Misconfigurations[]?;
    (.ID == "KSV-0017" or .AVDID == "AVD-KSV-0017") and .Status == $status)' "$tmp/result.json" >/dev/null
done

kustomize build kubernetes/clusters/homelab > "$tmp/render/homelab.yaml"
echo 'Trivy coverage by scope. Zero evaluations means no verified coverage.' >> "$GITHUB_STEP_SUMMARY"
for dir in infra/terraform "$tmp/render"; do
  scan "$dir"
  scope=terraform
  if [[ $dir == "$tmp/render" ]]; then scope=kubernetes; fi
  jq -r --arg scope "$scope" '[.Results[]?.Misconfigurations[]?] |
    [$scope,length,(map(select(.Status=="FAIL"))|length)] |
    "\(.[0]) — \(.[1]) evaluations, \(.[2]) advisory findings"' "$tmp/result.json" | tee -a "$GITHUB_STEP_SUMMARY"
  jq -r '.Results[]? | .Target as $target | .Misconfigurations[]? | select(.Status=="FAIL") |
    [.ID,.Severity,$target,(.CauseMetadata.StartLine|tostring)] | @tsv' "$tmp/result.json" | tee "$tmp/findings"
  head -n 3 "$tmp/findings" >> "$GITHUB_STEP_SUMMARY"
  if [[ $scope == kubernetes ]]; then
    jq -e 'any(.Results[]?.Misconfigurations[]?; .Type=="Kubernetes" or (.ID|startswith("KSV")))' "$tmp/result.json" >/dev/null
  fi
done
