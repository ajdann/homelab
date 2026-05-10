# Debugging scripts

Small, **manual** helpers for homelab troubleshooting. Run from your machine or from **Vagrant** (`cd /vagrant` so paths match).

| Script | Purpose |
|--------|---------|
| `diag-headlamp-oidc.sh` | Flux GitRepo/Kustomization, Headlamp OIDC Secret, Authentik Headlamp blueprints, K3s apiserver OIDC file, `headlamp-oidc-view` RBAC |

**Example (inside `k3s-master-1`):**

```bash
bash /vagrant/scripts/debugging/diag-headlamp-oidc.sh
```

Requires `sudo` + K3s kubeconfig (script defaults to `sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml`).

## Headlamp / Authentik: inspecting the `id_token` payload

You almost never need the **signature**; you want the **middle part** of the JWT (payload JSON) or the decoded claims.

### Option A — Browser DevTools (after signing into Headlamp)

1. Open Headlamp in **Chrome or Edge**.
2. **F12** → **Application** (Chrome) or **Storage** (Firefox).
3. Under **Storage**, select your Headlamp origin (e.g. `https://headlamp.<tailnet>`).
4. Open **Local storage** and **Session storage**; look for keys containing `oidc`, `token`, `auth`, or `id` (Headlamp’s keys can vary by version).
5. Copy the value that looks like three Base64 chunks separated by **`.`** (a JWT).  
   - If you only share it for debugging: paste into [jwt.io](https://jwt.io) **locally**, then copy **only the decoded payload** (JSON) and remove anything sensitive if needed.

### Option B — Network tab

1. **F12** → **Network**, enable **Preserve log**.
2. Sign out of Headlamp (if possible), then sign in again with Authentik.
3. Filter by **Fetch/XHR** or search responses for `id_token` or `access_token`.
4. Find the token response from Headlamp’s backend or the OIDC callback flow; copy the **`id_token`** string (or decode as above).

### Option C — Decode locally (no third-party site)

```bash
# TOKEN = full id_token (three dot-separated parts)
echo "$TOKEN" | cut -d. -f2 | tr '_-' '/+' | base64 -d 2>/dev/null | jq .
```

If `jq` is missing, omit `| jq .` and read the JSON manually.

### What to paste when asking for help

Prefer the **decoded payload JSON** (fields like `iss`, `aud`, `email`, `groups`, `sub`) with **secrets removed**. Do not paste `client_secret` or long-lived refresh tokens.
