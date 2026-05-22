#!/bin/bash
# Update Grafana node-exporter dashboard ConfigMap (too large for kubectl apply annotations).
set -eu
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
DASH="${1:-/vagrant/kubernetes/infrastructure/loki-stack/base/dashboards/node-exporter-full.json}"
NS=monitoring
CM=loki-stack-grafana-node-exporter-dashboard
kubectl create configmap "$CM" -n "$NS" \
  --from-file=homelab-node-exporter-full.json="$DASH" \
  --dry-run=client -o yaml | kubectl replace -f - --force
kubectl rollout restart deployment -n "$NS" -l app.kubernetes.io/name=grafana
kubectl rollout status deployment -n "$NS" -l app.kubernetes.io/name=grafana --timeout=120s
