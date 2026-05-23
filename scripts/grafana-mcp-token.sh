#!/usr/bin/env bash
# Create Grafana service account token for Cursor MCP; update .cursor/mcp.env
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KUBECONFIG="${KUBECONFIG:-${REPO_ROOT}/secrets/kubeconfig-tailscale}"
MCP_ENV="${REPO_ROOT}/.cursor/mcp.env"
NS=monitoring
SECRET=loki-stack-grafana
SVC=loki-stack-grafana
PORT=13030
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

auth="$(printf '%s:%s' "${admin_user}" "${admin_pass}" | base64 | tr -d '\n')"
api() {
  local method=$1 path=$2 body=${3:-}
  local args=(-sS -X "${method}" -H "Authorization: Basic ${auth}" -H "Accept: application/json")
  [[ -n "${body}" ]] && args+=(-H "Content-Type: application/json" -d "${body}")
  curl "${args[@]}" "http://127.0.0.1:${PORT}${path}"
}

echo "Port-forward svc/${SVC} ..."
"${K[@]}" port-forward -n "${NS}" "svc/${SVC}" "${PORT}:80" &
PF_PID=$!
trap 'kill "${PF_PID}" 2>/dev/null || true' EXIT
sleep 3

echo "Checking Grafana API ..."
api GET /api/org >/dev/null

search="$(api GET "/api/serviceaccounts/search?query=${SA_NAME}")"
sa_id="$(echo "${search}" | jq -r --arg n "${SA_NAME}" '.serviceAccounts[] | select(.name==$n) | .id' | head -1)"

if [[ -z "${sa_id}" || "${sa_id}" == "null" ]]; then
  echo "Creating service account ${SA_NAME} ..."
  create="$(api POST /api/serviceaccounts "{\"name\":\"${SA_NAME}\",\"role\":\"Viewer\",\"isDisabled\":false}")"
  sa_id="$(echo "${create}" | jq -r '.id')"
else
  echo "Reusing service account ${SA_NAME} (id=${sa_id}) ..."
fi

echo "Creating token ${TOKEN_NAME} ..."
token_json="$(api POST "/api/serviceaccounts/${sa_id}/tokens" "{\"name\":\"${TOKEN_NAME}\",\"secondsToLive\":0}")"
key="$(echo "${token_json}" | jq -r '.key')"
[[ -n "${key}" && "${key}" != "null" ]] || { echo "No token key in response" >&2; exit 1; }

grafana_url=""
if [[ -f "${REPO_ROOT}/secrets/.env" ]]; then
  domain="$(grep -E '^\s*TAILSCALE_DOMAIN\s*=' "${REPO_ROOT}/secrets/.env" | head -1 | cut -d= -f2- | tr -d ' "'\''')"
  [[ -n "${domain}" ]] && grafana_url="https://grafana.${domain}"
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

echo "Updated ${MCP_ENV} (token not printed). Reload Cursor MCP."
