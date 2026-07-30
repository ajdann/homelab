#!/usr/bin/env bash
set -euo pipefail

# Secrets come from the environment; never hardcode them in the repo.
CLIENT_ID="${DEX_CLIENT_ID:-headlampHomelabK8s}"
CLIENT_SECRET="${DEX_CLIENT_SECRET:?Set DEX_CLIENT_SECRET (Dex static client secret)}"
DEX_LOGIN="${DEX_LOGIN:-admin@homelab.local}"
DEX_PASSWORD="${DEX_PASSWORD:?Set DEX_PASSWORD (Dex static user password)}"
DEX=https://dex.tail1345c.ts.net
REDIRECT=https://headlamp.tail1345c.ts.net/oidc-callback
STATE=$(openssl rand -hex 16)
ENC_REDIRECT=$(python3 -c "import urllib.parse; print(urllib.parse.quote('${REDIRECT}', safe=''))")
AUTH_URL="${DEX}/auth?client_id=${CLIENT_ID}&redirect_uri=${ENC_REDIRECT}&response_type=code&scope=openid+profile+email+groups&state=${STATE}"

rm -f /tmp/dex-cookies.txt /tmp/dex-auth-h.txt
curl -sS -c /tmp/dex-cookies.txt -b /tmp/dex-cookies.txt -D /tmp/dex-auth-h.txt -o /dev/null "$AUTH_URL"
LOCAL_PATH=$(grep -i '^location:' /tmp/dex-auth-h.txt | tail -1 | awk '{print $2}' | tr -d '\r')
curl -sS -c /tmp/dex-cookies.txt -b /tmp/dex-cookies.txt -L "${DEX}${LOCAL_PATH}" -o /tmp/dex-auth.html -w "local_page=%{http_code}\n"
LOGIN_ACTION=$(grep -oP '<form[^>]*action="\K[^"]+' /tmp/dex-auth.html | head -1 | sed 's/&amp;/\&/g')
curl -sS -c /tmp/dex-cookies.txt -b /tmp/dex-cookies.txt \
  -X POST "${DEX}${LOGIN_ACTION}" \
  --data-urlencode "login=${DEX_LOGIN}" \
  --data-urlencode "password=${DEX_PASSWORD}" \
  -o /tmp/dex-callback.html -D /tmp/dex-login-headers.txt -w "login_post=%{http_code}\n"
CODE=$(grep -i '^location:' /tmp/dex-login-headers.txt | tail -1 | sed -n 's/.*code=\([^&]*\).*/\1/p' | tr -d '\r')
TOKEN_JSON=$(curl -sS -X POST "${DEX}/token" \
  -d "grant_type=authorization_code" \
  -d "code=${CODE}" \
  -d "redirect_uri=${REDIRECT}" \
  -d "client_id=${CLIENT_ID}" \
  -d "client_secret=${CLIENT_SECRET}")
echo "$TOKEN_JSON" | python3 -m json.tool > /tmp/token.json || { echo "$TOKEN_JSON"; exit 1; }
ID_TOKEN=$(python3 -c "import json; print(json.load(open('/tmp/token.json'))['id_token'])")
echo "$ID_TOKEN" > /tmp/id_token.jwt

python3 <<'PY'
import json, base64, ssl, urllib.request
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric.rsa import RSAPublicNumbers

token = open("/tmp/id_token.jwt").read().strip()
header_b64, payload_b64, sig_b64 = token.split(".")
def b64url_decode(s):
    s += "=" * (-len(s) % 4)
    return base64.urlsafe_b64decode(s)

header = json.loads(b64url_decode(header_b64))
payload = json.loads(b64url_decode(payload_b64))
print("kid", header.get("kid"))
print("iss", payload.get("iss"))
print("aud", payload.get("aud"))
print("groups", payload.get("groups"))

ctx = ssl.create_default_context()
with urllib.request.urlopen("https://dex.tail1345c.ts.net/keys", context=ctx) as resp:
    jwks = json.load(resp)
key = next(k for k in jwks["keys"] if k["kid"] == header["kid"])
n = int.from_bytes(b64url_decode(key["n"]), "big")
e = int.from_bytes(b64url_decode(key["e"]), "big")
pub = RSAPublicNumbers(e, n).public_key()
signed = b64url_decode(sig_b64)
data = f"{header_b64}.{payload_b64}".encode()
pub.verify(signed, data, padding.PKCS1v15(), hashes.SHA256())
print("jwt_signature=VALID")
PY

echo "=== K8s API 6443 ==="
curl -sS -o /tmp/k8s.json -w "http=%{http_code}\n" \
  -H "Authorization: Bearer ${ID_TOKEN}" \
  https://127.0.0.1:6443/api/v1/namespaces -k
cat /tmp/k8s.json | head -c 300; echo
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
kubectl auth whoami --token="$ID_TOKEN" 2>&1 || true
