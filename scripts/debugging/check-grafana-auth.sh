#!/bin/bash
set -eu
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
POD=$(kubectl get pod -n monitoring -l app.kubernetes.io/name=grafana -o jsonpath='{.items[0].metadata.name}')
echo "=== Grafana pod: $POD ==="
kubectl exec -n monitoring "$POD" -c grafana -- ls -la /var/lib/grafana/grafana.db
kubectl exec -n monitoring "$POD" -c grafana -- sh -c 'command -v sqlite3 >/dev/null && sqlite3 /var/lib/grafana/grafana.db "select count(*) as tokens from user_auth_token; select count(*) as users from user;" || echo sqlite3-missing'
echo "=== Authentik provider (grafana) ==="
kubectl get secret grafana-provider -n authentik -o jsonpath='{.data.grafana-provider\.yaml}' 2>/dev/null | base64 -d | head -40 || echo no-secret
echo "=== Test Authentik token URL from grafana pod ==="
kubectl exec -n monitoring "$POD" -c grafana -- wget -qO- --post-data='grant_type=client_credentials&client_id=grafanaHomelabK8s&client_secret=invalid' http://authentik-server.authentik.svc.cluster.local/application/o/token/ 2>&1 | head -c 200 || true
echo
