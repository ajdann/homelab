#!/usr/bin/env bash
# Run on k3s node: bash /vagrant/scripts/debugging/check-dex-oidc.sh
set -euo pipefail

DOMAIN="${TAILSCALE_DOMAIN:-${DOMAIN:-}}"
if [[ -z "${DOMAIN}" ]] && [[ -f /vagrant/secrets/.env ]]; then
  # shellcheck disable=SC1091
  source /vagrant/secrets/.env
  DOMAIN="${TAILSCALE_DOMAIN:-}"
fi
[[ -n "${DOMAIN}" ]] || { echo "Set TAILSCALE_DOMAIN or DOMAIN"; exit 1; }

K="${KUBECTL:-k3s kubectl}"
ISSUER="https://dex.${DOMAIN}"
DISCOVERY="${ISSUER}/.well-known/openid-configuration"

echo "=== Dex pods ==="
$K get pods -n dex -o wide 2>&1 || echo "(namespace dex not found yet)"

echo "=== Dex Service / Ingress ==="
$K get svc -n dex dex -o wide 2>&1 || true
$K get ingress -n dex dex -o wide 2>&1 || true

echo "=== In-cluster healthz ==="
if $K get deploy dex -n dex -o name >/dev/null 2>&1; then
  $K exec -n dex deploy/dex -- wget -qO- http://127.0.0.1:5556/healthz 2>&1 || echo "healthz FAILED"
else
  echo "Deployment dex not found"
fi

echo "=== In-cluster OIDC discovery ==="
$K run dex-oidc-check --rm -i --restart=Never --image=curlimages/curl:8.5.0 \
  --command -- curl -sfS -m 25 "http://dex.dex.svc.cluster.local:5556/.well-known/openid-configuration" \
  2>&1 | head -c 500 || echo "in-cluster discovery FAILED"
echo

echo "=== Node OIDC discovery (${DISCOVERY}) ==="
code="$(curl -sS -m 25 -o /tmp/dex-oidc-discovery.json -w '%{http_code}' "$DISCOVERY" || true)"
echo "HTTP ${code}"
if [[ -s /tmp/dex-oidc-discovery.json ]]; then
  head -c 500 /tmp/dex-oidc-discovery.json
  echo
fi

echo "=== K3s apiserver OIDC issuer (expect dex) ==="
if cfg="$(sudo cat /etc/rancher/k3s/config.yaml 2>/dev/null)"; then
  echo "$cfg" | grep -E 'oidc-issuer-url|oidc-client-id|oidc-groups-claim' || true
else
  echo "(no /etc/rancher/k3s/config.yaml)"
fi
