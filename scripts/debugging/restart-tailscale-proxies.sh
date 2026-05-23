#!/usr/bin/env bash
# Recreate Tailscale proxy StatefulSets so ProxyClass resource limits apply.
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
kubectl get statefulset -n tailscale -o name | while read -r sts; do
  echo "Deleting $sts to recreate with ProxyClass resources..."
  kubectl delete -n tailscale "$sts" --wait=false
done
echo "Proxies will recreate via the operator. Wait ~2m then check pods-missing-limits.sh"
