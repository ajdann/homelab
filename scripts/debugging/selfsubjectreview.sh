#!/usr/bin/env bash
set -euo pipefail
ID=$(cat /tmp/id_token.jwt)
curl -sS -X POST \
  -H "Authorization: Bearer ${ID}" \
  -H "Content-Type: application/json" \
  -d '{"apiVersion":"authentication.k8s.io/v1","kind":"SelfSubjectReview"}' \
  https://127.0.0.1:6443/apis/authentication.k8s.io/v1/selfsubjectreviews -k | python3 -m json.tool
