#!/usr/bin/env bash
# Encrypt one colocated overlay secret: plain -> enc (same directory).
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <path/to/name.secret.plain.yaml>" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLAIN="$1"
AGE_KEY="${ROOT}/secrets/age.key"

if [[ ! -f "${AGE_KEY}" ]]; then
  echo "Missing ${AGE_KEY} — run: make sops-setup" >&2
  exit 1
fi

if [[ ! -f "${PLAIN}" ]]; then
  echo "Missing ${PLAIN}" >&2
  exit 1
fi

ENC="${PLAIN%.plain.yaml}.enc.yaml"
export SOPS_AGE_KEY_FILE="${AGE_KEY}"
cd "${ROOT}"
sops --encrypt --input-type yaml --output-type yaml --output "${ENC}" "${PLAIN}"
echo "Wrote ${ENC}"
