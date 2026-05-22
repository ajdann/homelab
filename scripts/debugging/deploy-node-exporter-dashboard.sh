#!/bin/bash
# Update Grafana node-exporter dashboard ConfigMap (too large for kubectl apply annotations).
set -eu
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
DASH="${1:-/vagrant/kubernetes/infrastructure/loki-stack/base/dashboards/node-exporter-full.json}"
NS=monitoring
CM=loki-stack-grafana-node-exporter-dashboard
# Use replace (not apply): dashboard JSON exceeds last-applied-configuration size limit.
kubectl create configmap "$CM" -n "$NS" \
  --from-file=homelab-node-exporter-full.json="$DASH" \
  --dry-run=client -o yaml | kubectl replace -f - --force
# Restart before Flux reconciles (~1m) or the ConfigMap reverts to Git state.
kubectl rollout restart deployment/loki-stack-grafana -n "$NS"
kubectl rollout status deployment/loki-stack-grafana -n "$NS" --timeout=90s
echo "If panels revert after ~1m, commit dashboard JSON and push to the Flux dev branch."
