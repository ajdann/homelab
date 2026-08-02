# Seafile (homelab)

Seafile CE deployed via the official Helm chart (`seafile/ce` 13.0) with an in-namespace **MariaDB**
(`mariadb.yaml`) and **Redis** (`redis.yaml`) — the chart ships neither. Exposed at
`https://seafile.${DOMAIN}` through the shared **Envoy Gateway** (`httproute.yaml`), with default-deny
Cilium network policies co-located in `base/`.

## Secrets (SOPS)

`overlays/dev/seafile.secret.enc.yaml` → Secret `seafile-secret` (consumed via `envFrom`):

| Key | Purpose |
|-----|---------|
| `DB_ROOT_PASSWD` | MariaDB root password (must equal `MARIADB_ROOT_PASSWORD` in `mariadb.yaml`) |
| `SEAFILE_MYSQL_DB_PASSWORD` | Seafile DB user password (created on first init) |
| `INIT_SEAFILE_ADMIN_PASSWORD` | First-run admin password (admin = `admin@homelab.local`) |
| `JWT_PRIVATE_KEY` | Internal JWT signing key (>= 32 chars) |

Edit: `sops kubernetes/apps/seafile/overlays/dev/seafile.secret.enc.yaml`

## Dex OAuth (manual, one-time)

Seafile CE has **no declarative OAuth config** — settings live in `seahub_settings.py`, which is generated
on first init on the data PVC. The Dex static client (`seafileHomelabK8s`) and the home.lab CA mount
(`seafile-ca-trust`) are already wired; you only need to append the OAuth block after first boot. Get the client secret with
`sops -d kubernetes/apps/dex/overlays/dev/dex-config.secret.enc.yaml` (the `seafileHomelabK8s` entry):

```bash
kubectl -n seafile exec deploy/seafile -- sh -c 'update-ca-certificates'   # trust home.lab CA for seahub
kubectl -n seafile exec -it deploy/seafile -- sh -c "cat >> /shared/seafile/conf/seahub_settings.py <<'PY'

ENABLE_OAUTH = True
OAUTH_ENABLE_INSECURE_TRANSPORT = False
OAUTH_CLIENT_ID = 'seafileHomelabK8s'
OAUTH_CLIENT_SECRET = '<seafileHomelabK8s secret from dex-config.secret.enc.yaml>'
OAUTH_REDIRECT_URL = 'https://seafile.${DOMAIN}/oauth/callback/'
OAUTH_PROVIDER_DOMAIN = 'dex.${DOMAIN}'
OAUTH_AUTHORIZATION_URL = 'https://dex.${DOMAIN}/auth'
OAUTH_TOKEN_URL = 'https://dex.${DOMAIN}/token'
OAUTH_USER_INFO_URL = 'https://dex.${DOMAIN}/userinfo'
OAUTH_SCOPE = ['openid', 'profile', 'email']
OAUTH_ATTRIBUTE_MAP = {
    'email': (True, 'email'),
    'name': (False, 'name'),
}
PY"
kubectl -n seafile rollout restart deploy/seafile
```

Replace `${DOMAIN}` with your domain (`home.lab`). The redirect URL must match the Dex client exactly.

## Notes

- **Backing store:** MariaDB on a 5Gi PVC, Redis is ephemeral (cache only).
- **First boot** is slow (Seafile initializes the three databases). Watch `kubectl -n seafile logs deploy/seafile`.
- The chart references an `imagePullSecrets: regcred` that does not exist — harmless for the public
  Docker Hub images.
