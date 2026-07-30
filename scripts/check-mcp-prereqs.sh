#!/usr/bin/env bash
# Report MCP prerequisites for Cursor homelab project.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
issues=0

ok() { echo "[ok] $*"; }
warn() { echo "[warn] $*"; }
fail() { echo "[fail] $*"; issues=$((issues + 1)); }

echo "MCP prerequisite check (homelab)"
echo "Repo: ${REPO_ROOT}"
echo

command -v node >/dev/null && ok "node: $(node -v)" || fail "node: not found"
command -v npx >/dev/null && ok "npx: available" || fail "npx: not found"
command -v kubectl >/dev/null && ok "kubectl: available" || fail "kubectl: not found"
command -v tailscale >/dev/null && ok "tailscale: available" || warn "tailscale: not found (make kubeconfig-tailscale)"
command -v uv >/dev/null && ok "uv: $(uv --version 2>/dev/null)" || command -v uvx >/dev/null && ok "uvx: available" || fail "uv/uvx: not found — install uv"

FLUX_BIN="${REPO_ROOT}/.cursor/bin/flux-operator-mcp"
[[ -x "${FLUX_BIN}" ]] && ok "flux-operator-mcp: ${FLUX_BIN}" || command -v flux-operator-mcp >/dev/null && ok "flux-operator-mcp: on PATH" || fail "flux-operator-mcp: missing (.cursor/bin or PATH)"

[[ -f "${REPO_ROOT}/.cursor/mcp.json" ]] && ok ".cursor/mcp.json" || fail ".cursor/mcp.json missing"
[[ -f "${REPO_ROOT}/.cursor/mcp.env" ]] && ok ".cursor/mcp.env" || fail ".cursor/mcp.env missing — copy mcp.env.example"

KC="${REPO_ROOT}/secrets/kubeconfig-tailscale"
if [[ -f "${KC}" && -s "${KC}" ]]; then
  ok "secrets/kubeconfig-tailscale"
  if kubectl --kubeconfig "${KC}" get nodes >/dev/null 2>&1; then ok "kubectl get nodes"
  else fail "kubectl get nodes failed — make kubeconfig-tailscale"; fi
else
  fail "secrets/kubeconfig-tailscale missing — make kubeconfig-tailscale"
fi

MCP_ENV="${REPO_ROOT}/.cursor/mcp.env"
GRAFANA_TOKEN=""
if [[ -f "${MCP_ENV}" ]]; then
  if grep -qE '^[[:space:]]*GRAFANA_SERVICE_ACCOUNT_TOKEN[[:space:]]*=[[:space:]]*.{10,}' "${MCP_ENV}"; then
    ok "GRAFANA_SERVICE_ACCOUNT_TOKEN set"
    GRAFANA_TOKEN="$(sed -nE 's/^[[:space:]]*GRAFANA_SERVICE_ACCOUNT_TOKEN[[:space:]]*=[[:space:]]*(\S+).*/\1/p' "${MCP_ENV}" | head -n1)"
  else
    fail "GRAFANA_SERVICE_ACCOUNT_TOKEN empty — make grafana-mcp-token"
  fi
  grep -qE '^[[:space:]]*GRAFANA_URL[[:space:]]*=https?://' "${MCP_ENV}" && ok "GRAFANA_URL set" || warn "GRAFANA_URL missing"
fi

# Live-validate the Grafana token: a present-but-revoked/expired token still returns 401
# to the grafana MCP. Reuse the same pod-exec path as scripts/grafana-mcp-token.sh so this
# works without needing the Tailscale URL reachable from the host.
if [[ -n "${GRAFANA_TOKEN}" ]] && command -v kubectl >/dev/null && [[ -f "${KC}" ]]; then
  HTTP_CODE="$(kubectl --kubeconfig "${KC}" exec -n monitoring deploy/loki-stack-grafana -c grafana -- \
    sh -c "curl -s -o /dev/null -w '%{http_code}' -H 'Authorization: Bearer ${GRAFANA_TOKEN}' http://127.0.0.1:3000/api/org" 2>/dev/null)"
  case "${HTTP_CODE}" in
    200)     ok "Grafana token accepted (HTTP 200 /api/org)" ;;
    401|403) fail "Grafana token rejected (HTTP ${HTTP_CODE}) — make grafana-mcp-token, then reload Cursor" ;;
    *)       warn "Could not validate Grafana token live (HTTP '${HTTP_CODE}') — Grafana pod may be down or unreachable" ;;
  esac
fi

[[ -n "${GITHUB_PERSONAL_ACCESS_TOKEN:-}" ]] && ok "GITHUB_PERSONAL_ACCESS_TOKEN" || warn "GITHUB_PERSONAL_ACCESS_TOKEN not set (optional)"

echo
if [[ "${issues}" -eq 0 ]]; then
  echo "All required MCP prerequisites OK."
  exit 0
fi
echo "${issues} required item(s) missing."
exit 1
