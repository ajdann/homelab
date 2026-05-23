#!/bin/bash
# Drop stale Grafana session rows (fixes auth-tokens/rotate 401 after OAuth config changes).
set -eu
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
NS=monitoring
PVC=$(kubectl get pvc -n "$NS" -l app.kubernetes.io/name=grafana -o jsonpath='{.items[0].metadata.name}')
[ -n "$PVC" ] || { echo "No Grafana PVC in $NS"; exit 1; }
JOB=grafana-clear-sessions
kubectl delete job "$JOB" -n "$NS" --ignore-not-found
kubectl apply -f - <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: $JOB
  namespace: $NS
spec:
  ttlSecondsAfterFinished: 120
  template:
    spec:
      restartPolicy: Never
      containers:
        - name: clear
          image: alpine:3.20
          command:
            - sh
            - -c
            - |
              apk add --no-cache sqlite >/dev/null
              sqlite3 /data/grafana.db "DELETE FROM user_auth_token; SELECT 'deleted rows: ' || changes();"
          volumeMounts:
            - name: data
              mountPath: /data
      volumes:
        - name: data
          persistentVolumeClaim:
            claimName: $PVC
EOF
kubectl wait --for=condition=complete "job/$JOB" -n "$NS" --timeout=120s
kubectl logs "job/$JOB" -n "$NS"
kubectl delete job "$JOB" -n "$NS"
echo "Restart Grafana, then log in via Authentik in a private window."
