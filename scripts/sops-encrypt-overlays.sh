#!/usr/bin/env bash
# Encrypt all *.secret.plain.yaml under kubernetes/apps and kubernetes/infrastructure overlays.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGE_KEY="${ROOT}/secrets/age.key"

if [[ ! -f "${AGE_KEY}" ]]; then
  echo "Missing ${AGE_KEY} — run: make sops-setup" >&2
  exit 1
fi

export SOPS_AGE_KEY_FILE="${AGE_KEY}"
cd "${ROOT}"

count=0
while IFS= read -r -d '' plain; do
  enc="${plain%.plain.yaml}.enc.yaml"
  sops --encrypt --input-type yaml --output-type yaml --output "${enc}" "${plain}"
  echo "Wrote ${enc}"
  count=$((count + 1))
done < <(find kubernetes/apps kubernetes/infrastructure -name '*.secret.plain.yaml' -print0)

if [[ "${count}" -eq 0 ]]; then
  echo "No *.secret.plain.yaml files found." >&2
  exit 1
fi
