#!/usr/bin/env bash
# Run on k3s node: bash /vagrant/scripts/debugging/check-pocket-id-oidc.sh
set -euo pipefail
K="${KUBECTL:-sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml}"
ENV_FILE="${HOMELAB_ENV_FILE:-/vagrant/secrets/.env}"
DOMAIN="$(grep ^TAILSCALE_DOMAIN= "$ENV_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r' | xargs || true)"
if [[ -z "${DOMAIN}" ]] && [[ -f "${HOME}/.env" ]]; then
  DOMAIN="$(grep ^TAILSCALE_DOMAIN= "${HOME}/.env" | cut -d= -f2- | tr -d '\r' | xargs || true)"
fi
if [[ -z "${DOMAIN}" ]]; then
  echo "TAILSCALE_DOMAIN not found in ${ENV_FILE} or ~/.env"
  exit 1
fi

ISSUER="https://pocket-id.${DOMAIN}/"
DISCOVERY="${ISSUER}.well-known/openid-configuration"

echo "=== Pocket ID pods ==="
$K get pods -n pocket-id -o wide 2>&1 || echo "(namespace pocket-id not found yet)"
echo
echo "=== Pocket ID Service ==="
$K get svc -n pocket-id pocket-id -o wide 2>&1 || true
echo
echo "=== In-cluster healthz ==="
if $K get deploy pocket-id -n pocket-id -o name >/dev/null 2>&1; then
  $K exec -n pocket-id deploy/pocket-id -- wget -qO- http://127.0.0.1:1411/healthz 2>&1 || echo "healthz FAILED"
else
  echo "Deployment pocket-id not found"
fi
echo
echo "=== In-cluster OIDC discovery ==="
$K run pocket-id-oidc-check --rm -i --restart=Never --image=curlimages/curl:8.5.0 \
  --command -- curl -sfS -m 25 "http://pocket-id.pocket-id.svc.cluster.local:1411/.well-known/openid-configuration" \
  2>&1 | head -c 600 || echo "in-cluster discovery FAILED"
echo
echo
echo "=== Node: issuer DNS + OIDC discovery (apiserver JWKS prerequisite) ==="
echo "issuer=${ISSUER}"
host="${ISSUER#https://}"
host="${host%%/*}"
echo "host=${host}"
if getent hosts "$host" >/dev/null 2>&1; then
  getent hosts "$host"
else
  echo "getent hosts: FAILED (issuer hostname not resolvable on this node)"
fi
code="$(curl -sS -m 25 -o /tmp/pocket-id-oidc-discovery.json -w '%{http_code}' "$DISCOVERY" || true)"
echo "GET ${DISCOVERY}: HTTP ${code}"
if [[ -s /tmp/pocket-id-oidc-discovery.json ]]; then
  head -c 500 /tmp/pocket-id-oidc-discovery.json
  echo
fi
echo
echo "=== K3s apiserver OIDC issuer (expect pocket-id) ==="
if cfg=$(sudo cat /etc/rancher/k3s/config.yaml 2>/dev/null); then
  echo "$cfg" | grep -E 'oidc-issuer-url|oidc-client-id|oidc-groups-claim' || true
else
  echo "No /etc/rancher/k3s/config.yaml"
fi
