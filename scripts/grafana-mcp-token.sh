#!/usr/bin/env bash
# Create Grafana service account token for Cursor MCP; update .cursor/mcp.env
# Uses kubectl exec + curl inside the Grafana pod (no port-forward).
# Requires auth.basic enabled on Grafana (API only; OAuth-only UI is fine).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KUBECONFIG="${KUBECONFIG:-${REPO_ROOT}/secrets/kubeconfig-tailscale}"
MCP_ENV="${REPO_ROOT}/.cursor/mcp.env"
NS=monitoring
SECRET=loki-stack-grafana
DEPLOY=loki-stack-grafana
SA_NAME=cursor-mcp
TOKEN_NAME="cursor-mcp-$(date +%Y%m%d%H%M%S)"

if [[ ! -f "${KUBECONFIG}" ]]; then
  echo "Kubeconfig not found: ${KUBECONFIG}. Run: make kubeconfig-tailscale" >&2
  exit 1
fi

export KUBECONFIG
K=(kubectl --kubeconfig "${KUBECONFIG}")

admin_user="$("${K[@]}" get secret "${SECRET}" -n "${NS}" -o jsonpath='{.data.admin-user}' 2>/dev/null | base64 -d 2>/dev/null || echo admin)"
admin_pass="$("${K[@]}" get secret "${SECRET}" -n "${NS}" -o jsonpath='{.data.admin-password}' | base64 -d)"

grafana_curl() {
  local method=${1:-GET} path=$2 body=${3:-}
  local url="http://127.0.0.1:3000${path}"
  local cmd
  if [[ "${method}" == POST && -n "${body}" ]]; then
    local b64
    b64="$(printf '%s' "${body}" | base64 -w0 2>/dev/null || printf '%s' "${body}" | base64)"
    cmd="echo ${b64} | base64 -d | curl -sS -u '${admin_user}:${admin_pass}' -X POST -H 'Content-Type: application/json' -d @- ${url}"
  else
    cmd="curl -sS -u '${admin_user}:${admin_pass}' ${url}"
  fi
  "${K[@]}" exec -n "${NS}" "deploy/${DEPLOY}" -c grafana -- sh -c "${cmd}"
}

echo "Checking Grafana API via pod exec ..."
if ! grafana_curl GET /api/org >/dev/null; then
  cat <<EOF >&2
Grafana admin API failed. Ensure auth.basic.enabled=true on loki-stack Grafana.
Flux: commit helm-release.yaml change and reconcile, or merge-patch auth.basic enabled.
Manual fallback: Grafana UI (Authentik) -> Service accounts -> ${SA_NAME} -> Add token -> .cursor/mcp.env
EOF
  exit 1
fi

echo "Finding or creating service account ${SA_NAME} ..."
search="$(grafana_curl GET "/api/serviceaccounts/search?query=${SA_NAME}")"
sa_id="$(echo "${search}" | jq -r --arg n "${SA_NAME}" '.serviceAccounts[] | select(.name==$n) | .id' | head -1)"

if [[ -z "${sa_id}" || "${sa_id}" == "null" ]]; then
  echo "Creating service account ${SA_NAME} ..."
  create="$(grafana_curl POST /api/serviceaccounts "{\"name\":\"${SA_NAME}\",\"role\":\"Viewer\"}")"
  sa_id="$(echo "${create}" | jq -r '.id')"
  [[ -n "${sa_id}" && "${sa_id}" != "null" ]] || {
    echo "Grafana service account create failed: ${create}" >&2
    exit 1
  }
else
  echo "Reusing service account ${SA_NAME} (id=${sa_id}) ..."
fi

echo "Creating token ${TOKEN_NAME} ..."
token_json="$(grafana_curl POST "/api/serviceaccounts/${sa_id}/tokens" "{\"name\":\"${TOKEN_NAME}\",\"secondsToLive\":0}")"
key="$(echo "${token_json}" | jq -r '.key')"
[[ -n "${key}" && "${key}" != "null" ]] || { echo "No token key in response: ${token_json}" >&2; exit 1; }

grafana_url=""
if [[ -f "${REPO_ROOT}/secrets/.env" ]]; then
  domain="$(grep -E '^\s*TAILSCALE_DOMAIN\s*=' "${REPO_ROOT}/secrets/.env" | head -1 | cut -d= -f2- | tr -d ' "'\''')"
  [[ -n "${domain}" && "${domain}" != "example.ts.net" ]] && grafana_url="https://grafana.${domain}"
fi

[[ -f "${MCP_ENV}" ]] || cp "${REPO_ROOT}/.cursor/mcp.env.example" "${MCP_ENV}"

tmp="$(mktemp)"
if grep -q '^[[:space:]]*GRAFANA_SERVICE_ACCOUNT_TOKEN[[:space:]]*=' "${MCP_ENV}"; then
  sed "s|^[[:space:]]*GRAFANA_SERVICE_ACCOUNT_TOKEN[[:space:]]*=.*|GRAFANA_SERVICE_ACCOUNT_TOKEN=${key}|" "${MCP_ENV}" >"${tmp}"
else
  cp "${MCP_ENV}" "${tmp}"
  echo "GRAFANA_SERVICE_ACCOUNT_TOKEN=${key}" >>"${tmp}"
fi
if [[ -n "${grafana_url}" ]]; then
  if grep -q '^[[:space:]]*GRAFANA_URL[[:space:]]*=' "${tmp}"; then
    sed -i "s|^[[:space:]]*GRAFANA_URL[[:space:]]*=.*|GRAFANA_URL=${grafana_url}|" "${tmp}"
  else
    echo "GRAFANA_URL=${grafana_url}" >>"${tmp}"
  fi
fi
mv "${tmp}" "${MCP_ENV}"

echo "Updated ${MCP_ENV} (token not printed). Reload Cursor (Developer: Reload Window)."
