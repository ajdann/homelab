#!/usr/bin/env bash
set -euo pipefail
ID=$(cat /tmp/id_token.jwt)
H="Authorization: Bearer ${ID}"
test_api() {
  local path="$1"
  curl -sS -o /dev/null -w "$path -> %{http_code}\n" -H "$H" "https://127.0.0.1:6443${path}" -k
}
test_api /api/v1/namespaces
test_api /api/v1/nodes
test_api /apis/apps/v1/deployments
test_api /apis/metrics.k8s.io/v1beta1/nodes
curl -sS -X POST -H "$H" -H "Content-Type: application/json" \
  -d '{"apiVersion":"authorization.k8s.io/v1","kind":"SelfSubjectRulesReview"}' \
  https://127.0.0.1:6443/apis/authorization.k8s.io/v1/selfsubjectrulesreviews -k \
  -w "selfsubjectrulesreview -> %{http_code}\n" -o /dev/null
