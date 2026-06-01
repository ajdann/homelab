#!/usr/bin/env bash
set -eu
KUBECTL="sudo /usr/local/bin/k3s kubectl"
ENV_FILE="${HOMELAB_ENV_FILE:-/vagrant/secrets/.env}"
DOMAIN="$(grep ^TAILSCALE_DOMAIN= "$ENV_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r' | xargs || echo 'tail1345c.ts.net')"

echo "=== OAuth authorize via in-cluster Pocket ID (expect 302 to login, not 500) ==="
$KUBECTL exec -n monitoring deploy/loki-stack-grafana -c grafana -- wget -S -O /dev/null \
  "http://pocket-id.pocket-id.svc.cluster.local:1411/authorize?client_id=grafanaHomelabK8s&response_type=code&redirect_uri=https%3A%2F%2Fgrafana.${DOMAIN}%2Flogin%2Fgeneric_oauth&scope=openid+profile+email+offline_access&state=test&code_challenge=test&code_challenge_method=S256" \
  2>&1 | head -15

echo "=== Pocket ID pod status ==="
$KUBECTL get pods -n pocket-id -o wide 2>&1 || true
