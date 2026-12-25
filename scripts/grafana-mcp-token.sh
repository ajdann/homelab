#!/usr/bin/env bash
# Create Grafana service account token for Cursor MCP; update .cursor/mcp.env
# Uses local curl over a temporary loopback port-forward.
# Requires auth.basic enabled on Grafana (API only; OAuth-only UI is fine).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KUBECONFIG="${KUBECONFIG:-${REPO_ROOT}/secrets/kubeconfig-tailscale}"
MCP_ENV="${REPO_ROOT}/.cursor/mcp.env"
NS=monitoring
SECRET=grafana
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

forward_log="$(mktemp)"
forward_pid=""
cleanup() {
  if [[ -n "$forward_pid" ]]; then
    kill "$forward_pid" 2>/dev/null || true
    wait "$forward_pid" 2>/dev/null || true
  fi
  rm -f -- "$forward_log"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
"${K[@]}" port-forward -n "$NS" svc/grafana --address 127.0.0.1 :80 >"$forward_log" 2>&1 &
forward_pid=$!
local_port=""
for ((attempt=0; attempt<100; attempt++)); do
  local_port="$(sed -nE 's/^Forwarding from 127\.0\.0\.1:([0-9]+) ->.*/\1/p' "$forward_log" | head -1)"
  [[ -n "$local_port" ]] && break
  kill -0 "$forward_pid" 2>/dev/null || break
  sleep 0.2
done
if [[ -z "$local_port" ]]; then
  cat "$forward_log" >&2
  exit 1
fi

admin_auth="$(printf '%s:%s' "$admin_user" "$admin_pass" | base64 | tr -d '\r\n')"
grafana_curl() {
  local method=$1 path=$2 body=${3:-}
  local -a args=(--fail --silent --show-error --connect-timeout 5 --max-time 20 --noproxy 127.0.0.1 --request "$method")
  if [[ -n "$body" ]]; then
    args+=(--header 'Content-Type: application/json' --data "$body")
  fi
  printf 'header = "Authorization: Basic %s"\n' "$admin_auth" |
    curl -q --config - "${args[@]}" "http://127.0.0.1:$local_port$path"
}

echo "Checking Grafana API through a local port-forward ..."
grafana_curl GET /api/org >/dev/null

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
