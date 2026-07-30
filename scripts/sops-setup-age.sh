#!/usr/bin/env bash
# Generate secrets/age.key (gitignored) and ensure .sops.yaml contains the public key.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGE_KEY="${ROOT}/secrets/age.key"
SOPS_YAML="${ROOT}/.sops.yaml"

mkdir -p "${ROOT}/secrets"

if [[ ! -f "${AGE_KEY}" ]]; then
  echo "Generating ${AGE_KEY} ..."
  age-keygen -o "${AGE_KEY}"
  chmod 600 "${AGE_KEY}"
else
  echo "Using existing ${AGE_KEY}"
fi

PUB="$(age-keygen -y "${AGE_KEY}")"
echo "Age public key: ${PUB}"

cat > "${SOPS_YAML}" <<EOF
# Public Age key only — private key in secrets/age.key (gitignored). Regenerate: make sops-setup
creation_rules:
  - path_regex: .*\\.secret\\.(plain|enc)\\.yaml\$
    encrypted_regex: ^(data|stringData)\$
    age: ${PUB}
EOF

echo "Wrote ${SOPS_YAML}"
echo "Next: make sops-encrypt-overlays  (after editing *.secret.plain.yaml)"
