#!/usr/bin/env bash
# Run on k3s node: bash /path/to/test-dex-headlamp-token.sh
set -euo pipefail

# Secrets come from the environment; never hardcode them in the repo.
CLIENT_ID="${DEX_CLIENT_ID:-headlampHomelabK8s}"
CLIENT_SECRET="${DEX_CLIENT_SECRET:?Set DEX_CLIENT_SECRET (Dex static client secret)}"
DEX_LOGIN="${DEX_LOGIN:-admin@homelab.local}"
DEX_PASSWORD="${DEX_PASSWORD:?Set DEX_PASSWORD (Dex static user password)}"
DEX=https://dex.tail1345c.ts.net
REDIRECT=https://headlamp.tail1345c.ts.net/oidc-callback

VERIFIER=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-43)
CHALLENGE=$(printf %s "$VERIFIER" | openssl dgst -binary -sha256 | openssl base64 | tr -d "=+/" | tr "/+" "_-")
STATE=$(openssl rand -hex 16)

AUTH_URL="${DEX}/auth?client_id=${CLIENT_ID}&redirect_uri=$(python3 -c "import urllib.parse; print(urllib.parse.quote('${REDIRECT}', safe=''))")&response_type=code&scope=openid+profile+email+groups&state=${STATE}&code_challenge=${CHALLENGE}&code_challenge_method=S256"

echo "=== Dex login (PKCE) ==="
# Dex /auth often 302 -> /auth/local; follow redirects to reach the login form.
curl -sS -c /tmp/dex-cookies.txt -b /tmp/dex-cookies.txt -L "$AUTH_URL" -o /tmp/dex-auth.html -w "auth_page=%{http_code}\n"

LOGIN_ACTION=$(grep -oP 'action="\K[^"]+' /tmp/dex-auth.html | head -1 || true)
if [[ -z "$LOGIN_ACTION" ]]; then
  echo "No login form"; head -20 /tmp/dex-auth.html; exit 1
fi

curl -sS -c /tmp/dex-cookies.txt -b /tmp/dex-cookies.txt \
  -X POST "${DEX}${LOGIN_ACTION}" \
  --data-urlencode "login=${DEX_LOGIN}" \
  --data-urlencode "password=${DEX_PASSWORD}" \
  -o /tmp/dex-callback.html -D /tmp/dex-login-headers.txt -w "login_post=%{http_code}\n"

CODE=""
if grep -qi '^location:.*code=' /tmp/dex-login-headers.txt; then
  CODE=$(grep -i '^location:' /tmp/dex-login-headers.txt | tail -1 | sed -n 's/.*code=\([^&]*\).*/\1/p')
fi
if [[ -z "$CODE" ]]; then
  CODE=$(grep -oP 'code=\K[^&"]+' /tmp/dex-callback.html 2>/dev/null | head -1 || true)
fi
if [[ -z "$CODE" ]]; then
  echo "No auth code"; cat /tmp/dex-login-headers.txt; head -30 /tmp/dex-callback.html; exit 1
fi
echo "auth_code=ok"

TOKEN_JSON=$(curl -sS -X POST "${DEX}/token" \
  -d "grant_type=authorization_code" \
  -d "code=${CODE}" \
  -d "redirect_uri=${REDIRECT}" \
  -d "client_id=${CLIENT_ID}" \
  -d "client_secret=${CLIENT_SECRET}" \
  -d "code_verifier=${VERIFIER}")

ID_TOKEN=$(echo "$TOKEN_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('id_token',''))")
ACCESS=$(echo "$TOKEN_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('access_token',''))")
[[ -n "$ID_TOKEN" ]] || { echo "token response: $TOKEN_JSON"; exit 1; }

python3 <<PY
import base64, json
tok = """$ID_TOKEN"""
for i, name in enumerate(["header", "payload"]):
    pad = "=" * (-len(tok.split(".")[i]) % 4)
    print(name, json.dumps(json.loads(base64.urlsafe_b64decode(tok.split(".")[i] + pad)), indent=2))
PY

echo "=== K8s API test (id_token) ==="
curl -sS -o /tmp/k8s-id.json -w "http=%{http_code}\n" \
  -H "Authorization: Bearer ${ID_TOKEN}" \
  https://127.0.0.1:6443/api/v1/namespaces -k
head -c 300 /tmp/k8s-id.json; echo

echo "=== K8s API test (access_token) ==="
curl -sS -o /tmp/k8s-acc.json -w "http=%{http_code}\n" \
  -H "Authorization: Bearer ${ACCESS}" \
  https://127.0.0.1:6443/api/v1/namespaces -k
head -c 300 /tmp/k8s-acc.json; echo

echo "=== apiserver oidc config ==="
grep oidc /etc/rancher/k3s/config.yaml || true
