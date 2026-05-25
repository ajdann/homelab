#!/usr/bin/env bash
set -euo pipefail
ENV_FILE="${1:-/mnt/d/work/homelab/secrets/.env}"
CID=$(grep '^TAILSCALE_CLIENT_ID=' "$ENV_FILE" | cut -d= -f2- | tr -d '\r')
CS=$(grep '^TAILSCALE_CLIENT_SECRET=' "$ENV_FILE" | cut -d= -f2- | tr -d '\r')
TOK=$(curl -sf -X POST 'https://api.tailscale.com/api/v2/oauth/token' \
  -d "client_id=$CID" -d "client_secret=$CS" -d 'grant_type=client_credentials' | jq -r .access_token)
echo "=== Tailnet devices (k8s-related) ==="
curl -sf -H "Authorization: Bearer $TOK" 'https://api.tailscale.com/api/v2/tailnet/-/devices' \
  | jq -r '.devices[] | select(.hostname|test("tailscale-operator|k3s-master|homepage|authentik|headlamp|grafana|policy|ts-")) | "\(.hostname)  tags=\(.tags|join(","))  lastSeen=\(.lastSeen[0:19])"'
