#!/usr/bin/env bash
set -euo pipefail
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
for crb in headlamp-oidc-view headlamp-oidc-nodes headlamp-oidc-authz; do
  kubectl patch clusterrolebinding "$crb" --type=json \
    -p='[{"op":"replace","path":"/subjects/1/name","value":"admin@homelab.local"}]'
done
kubectl auth can-i list namespaces --as=admin@homelab.local
bash /tmp/test-dex-token-node.sh >/dev/null
ID=$(cat /tmp/id_token.jwt)
curl -sS -o /tmp/k8s.json -w "http=%{http_code}\n" \
  -H "Authorization: Bearer ${ID}" \
  https://127.0.0.1:6443/api/v1/namespaces -k
head -c 250 /tmp/k8s.json; echo

