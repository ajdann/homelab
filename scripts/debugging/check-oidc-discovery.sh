#!/usr/bin/env bash
# Run on k3s node: bash /vagrant/scripts/debugging/check-oidc-discovery.sh
set -euo pipefail
ENV_FILE="${HOMELAB_ENV_FILE:-/vagrant/secrets/.env}"
DOMAIN="$(grep ^TAILSCALE_DOMAIN= "$ENV_FILE" | cut -d= -f2- | tr -d '\r' | xargs)"
echo "TAILSCALE_DOMAIN=${DOMAIN}"
URL="https://authentik.${DOMAIN}/application/o/headlamp-app/.well-known/openid-configuration"
code="$(curl -sS -m 25 -o /tmp/oidc-discovery-body.txt -w '%{http_code}' "$URL" || true)"
echo "HTTP ${code}"
if [[ -s /tmp/oidc-discovery-body.txt ]]; then
  head -c 500 /tmp/oidc-discovery-body.txt
  echo
fi
