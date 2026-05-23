#!/usr/bin/env bash
# Trigger Kyverno background rescan and wait for reports controller.
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"

echo "Annotating ClusterPolicies to trigger background scan..."
for p in $(kubectl get clusterpolicy -o jsonpath='{.items[*].metadata.name}'); do
  kubectl annotate clusterpolicy "$p" policies.kyverno.io/trigger="$(date -Iseconds)" --overwrite
done

echo "Restarting Kyverno reports controller..."
kubectl rollout restart deployment -n kyverno -l app.kubernetes.io/component=reports-controller 2>/dev/null \
  || kubectl rollout restart deployment -n kyverno

kubectl rollout status deployment -n kyverno -l app.kubernetes.io/component=reports-controller --timeout=120s 2>/dev/null || true
echo "Done. Wait 2-5 minutes, then run summarize-policy-fails.sh"
