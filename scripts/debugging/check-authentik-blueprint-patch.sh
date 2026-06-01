#!/bin/bash
set -eu
KUBECTL="sudo /usr/local/bin/k3s kubectl"
echo "=== gitea-provider blueprint metadata ==="
$KUBECTL get secret gitea-provider -n authentik -o jsonpath='{.data.gitea-provider\.yaml}' | base64 -d | head -20
echo "=== duplicate errors last 10m ==="
$KUBECTL logs -n authentik -l app.kubernetes.io/component=worker --since=10m 2>/dev/null \
  | grep -c 'duplicate key value violates unique constraint' || echo 0
