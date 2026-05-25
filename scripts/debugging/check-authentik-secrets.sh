#!/bin/bash
set -eu
KUBECTL="sudo /usr/local/bin/k3s kubectl"
for s in gitea-provider nextcloud-provider; do
  echo "=== $s keys ==="
  $KUBECTL get secret "$s" -n authentik -o jsonpath='{.data}' | head -c 500
  echo
  echo "=== $s decoded head ==="
  key="${s/-provider/}-provider.yaml"
  key="${s}.yaml"
  $KUBECTL get secret "$s" -n authentik -o jsonpath="{.data.${s}\\.yaml}" 2>/dev/null | base64 -d | head -5 || echo "missing"
  echo
done
