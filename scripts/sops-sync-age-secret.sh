#!/usr/bin/env bash
# Push secrets/age.key to flux-system/sops-age on the cluster (existing installs).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGE_KEY="${ROOT}/secrets/age.key"
KUBECONFIG="${KUBECONFIG:-${ROOT}/secrets/kubeconfig-tailscale}"

if [[ ! -f "${AGE_KEY}" ]]; then
  echo "Missing ${AGE_KEY} — run: bash scripts/sops-setup-age.sh" >&2
  exit 1
fi

if [[ ! -f "${KUBECONFIG}" ]]; then
  echo "Missing kubeconfig at ${KUBECONFIG} — run: make kubeconfig-tailscale" >&2
  exit 1
fi

kubectl --kubeconfig "${KUBECONFIG}" create namespace flux-system --dry-run=client -o yaml | kubectl --kubeconfig "${KUBECONFIG}" apply -f -

kubectl --kubeconfig "${KUBECONFIG}" create secret generic sops-age \
  --namespace flux-system \
  --from-file=age.agekey="${AGE_KEY}" \
  --dry-run=client -o yaml | \
  kubectl --kubeconfig "${KUBECONFIG}" label --local -f - \
    app.kubernetes.io/managed-by=ansible --dry-run=client -o yaml | \
  kubectl --kubeconfig "${KUBECONFIG}" apply -f -

echo "Applied flux-system/sops-age"
