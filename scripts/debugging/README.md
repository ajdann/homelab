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

**Important:** Current Headlamp often keeps OIDC tokens in **httpOnly cookies** (server-side session), **not** in `localStorage`. Keys like `cached-current-theme`, `headlamp-userId`, and `settings` are normal UI data — they are **not** the OIDC JWT.

### Option A — Network tab (most reliable)

1. **F12** → **Network** → enable **Preserve log**.
2. Use Headlamp until it hits the API (open a cluster view or refresh the workloads page).
3. Click a failing or successful request to Headlamp’s backend (same host as the UI, paths often under `/clusters/...`).
4. Open **Headers** → **Request headers** → find **`Authorization: Bearer eyJ...`**.
5. Copy only the part after `Bearer ` (the JWT). Decode locally (Option D) or in [jwt.io](https://jwt.io) **offline**; share **only the payload JSON** if asking for help.

### Option B — Application → Cookies

1. **F12** → **Application** → **Cookies** → your Headlamp origin.
2. Look for cookies whose names suggest auth/session (exact names vary by Headlamp version).
3. **HttpOnly** cookies still show a **Value** in Chrome’s cookie table for debugging; page JavaScript cannot read them, but you can copy the value from DevTools if present.

### Option C — Older / alternate builds (storage)

Some builds may still put a JWT in **Session storage**; check there if cookies + Network show nothing obvious.

### Option D — Decode locally (no third-party site)

```bash
# TOKEN = full JWT (three dot-separated parts), e.g. from Authorization: Bearer
echo "$TOKEN" | cut -d. -f2 | tr '_-' '/+' | base64 -d 2>/dev/null | jq .
```

If `jq` is missing, omit `| jq .` and read the JSON manually.

### What to paste when asking for help

Prefer the **decoded payload JSON** (fields like `iss`, `aud`, `email`, `groups`, `sub`) with **secrets removed**. Do not paste `client_secret` or long-lived refresh tokens.
