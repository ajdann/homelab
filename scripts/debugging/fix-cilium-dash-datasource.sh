#!/usr/bin/env bash
# Point the provisioned Cilium/Hubble dashboards at the real Prometheus datasource uid.
set -euo pipefail
DIR="${1:-/mnt/d/work/homelab/kubernetes/infrastructure/loki-stack/base/dashboards}"
for f in cilium-agent.json cilium-operator.json hubble.json; do
  p="$DIR/$f"
  before=$(grep -c 'DS_PROMETHEUS' "$p" || true)
  sed -i 's/${DS_PROMETHEUS}/prometheus/g' "$p"
  after=$(grep -c 'DS_PROMETHEUS' "$p" || true)
  echo "$f: DS_PROMETHEUS refs before=$before after=$after"
done
