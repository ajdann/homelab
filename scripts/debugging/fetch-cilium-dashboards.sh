#!/usr/bin/env bash
# Download official Cilium/Hubble Grafana dashboards (pinned to the Cilium chart version)
# into the loki-stack dashboards folder.
set -euo pipefail
VER="${1:-v1.17.4}"
DEST="${DASH_DEST:-/mnt/d/work/homelab/kubernetes/infrastructure/loki-stack/base/dashboards}"
BASE="https://raw.githubusercontent.com/cilium/cilium/${VER}/install/kubernetes/cilium/files"

declare -A MAP=(
  ["cilium-agent/dashboards/cilium-dashboard.json"]="cilium-agent.json"
  ["hubble/dashboards/hubble-dashboard.json"]="hubble.json"
  ["hubble/dashboards/hubble-dns-dashboard.json"]="hubble-dns.json"
  ["cilium-operator/dashboards/cilium-operator-dashboard.json"]="cilium-operator.json"
)

for src in "${!MAP[@]}"; do
  out="$DEST/${MAP[$src]}"
  code=$(curl -sSL -o "$out" -w "%{http_code}" "$BASE/$src" || echo "000")
  if [[ "$code" == "200" ]]; then
    echo "OK   $src -> ${MAP[$src]}"
  else
    echo "MISS $src (HTTP $code)"
    rm -f "$out"
  fi
done
echo "Saved to: $DEST"
ls -1 "$DEST"
