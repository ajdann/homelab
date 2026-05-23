#!/usr/bin/env bash
# Bootstrap Cursor MCP prerequisites. Safe to re-run.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLUX_VERSION="${FLUX_VERSION:-0.49.0}"
BIN_DIR="${REPO_ROOT}/.cursor/bin"
MCP_ENV="${REPO_ROOT}/.cursor/mcp.env"
KC="${REPO_ROOT}/secrets/kubeconfig-tailscale"

step() { echo ""; echo "==> $*"; }

step "Ensure directories"
mkdir -p "${REPO_ROOT}/secrets" "${BIN_DIR}"

step "Write .cursor/mcp.env"
KUBE_PATH="${KC}"
GRAFANA_URL="https://grafana.example.ts.net"
if [[ -f "${REPO_ROOT}/secrets/.env" ]]; then
  domain="$(grep -E '^[[:space:]]*TAILSCALE_DOMAIN[[:space:]]*=' "${REPO_ROOT}/secrets/.env" | head -1 | cut -d= -f2- | tr -d " \"'")"
  if [[ -n "${domain}" && "${domain}" != "example.ts.net" ]]; then
    GRAFANA_URL="https://grafana.${domain}"
  fi
fi
[[ -f "${MCP_ENV}" ]] || cp "${REPO_ROOT}/.cursor/mcp.env.example" "${MCP_ENV}"
tmp="$(mktemp)"
while IFS= read -r line; do
  if [[ "${line}" =~ ^[[:space:]]*KUBECONFIG[[:space:]]*= ]]; then echo "KUBECONFIG=${KUBE_PATH}"
  elif [[ "${line}" =~ ^[[:space:]]*GRAFANA_URL[[:space:]]*= ]]; then echo "GRAFANA_URL=${GRAFANA_URL}"
  else echo "${line}"; fi
done < "${MCP_ENV}" > "${tmp}"
mv "${tmp}" "${MCP_ENV}"
echo "  KUBECONFIG=${KUBE_PATH}"
echo "  GRAFANA_URL=${GRAFANA_URL}"

step "Install flux-operator-mcp"
FLUX_BIN="${BIN_DIR}/flux-operator-mcp"
if [[ -x "${FLUX_BIN}" ]]; then
  echo "  Already present: ${FLUX_BIN}"
else
  arch="$(uname -m)"
  os="$(uname -s | tr '[:upper:]' '[:lower:]')"
  case "${arch}" in
    x86_64|amd64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) echo "Unsupported arch: ${arch}"; exit 1 ;;
  esac
  url="https://github.com/controlplaneio-fluxcd/flux-operator/releases/download/v${FLUX_VERSION}/flux-operator-mcp_${FLUX_VERSION}_${os}_${arch}.tar.gz"
  if [[ "${os}" == "darwin" || "${os}" == "linux" ]]; then
    curl -fsSL "${url}" | tar -xz -C "${BIN_DIR}" flux-operator-mcp
    chmod +x "${FLUX_BIN}"
  else
    echo "Use setup-mcp-prereqs.ps1 on Windows"
    exit 1
  fi
fi

step "Tailscale kubeconfig"
if command -v tailscale >/dev/null; then
  bash "${REPO_ROOT}/scripts/kubeconfig-tailscale.sh"
else
  echo "[warn] tailscale not found - run kubeconfig-tailscale when installed"
fi

step "Grafana MCP token"
if [[ -f "${KC}" && -s "${KC}" ]]; then
  bash "${REPO_ROOT}/scripts/grafana-mcp-token.sh" || echo "[warn] grafana-mcp-token failed"
else
  echo "[warn] no kubeconfig - skip grafana-mcp-token"
fi

step "Verify"
bash "${REPO_ROOT}/scripts/check-mcp-prereqs.sh"
