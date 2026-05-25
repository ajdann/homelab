#!/bin/bash
set -eu
KUBECTL="sudo /usr/local/bin/k3s kubectl"

echo "=== OAuth authorize (expect 302 to login, not 500) ==="
$KUBECTL exec -n monitoring deploy/loki-stack-grafana -c grafana -- wget -S -O /dev/null \
  "http://authentik-server.authentik.svc.cluster.local/application/o/authorize/?client_id=grafanaHomelabK8s&response_type=code&redirect_uri=https%3A%2F%2Fgrafana.tail1345c.ts.net%2Flogin%2Fgeneric_oauth&scope=openid+profile+email+offline_access&state=test" \
  2>&1 | head -15

echo "=== Worker blueprint discovery errors (last hour) ==="
$KUBECTL logs -n authentik -l app.kubernetes.io/component=worker --since=1h 2>/dev/null \
  | grep -c 'duplicate key value violates unique constraint' || true
