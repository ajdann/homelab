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

Seafile CE has **no declarative OAuth config** — settings live in `seahub_settings.py`, generated on first
init on the data PVC. Everything else is wired declaratively:

- Dex static client `seafileHomelabK8s` (`kubernetes/apps/dex/overlays/dev/dex-config.secret.enc.yaml`).
- CA trust: seahub's Python `requests` uses certifi (**not** the system store) and the chart drops custom
  env keys, so the OAuth block below sets `REQUESTS_CA_BUNDLE` via `os.environ` to the mounted home.lab CA
  (`helm-release.yaml` mounts it at `/usr/local/share/ca-certificates/home-lab-ca.crt`). No
  `update-ca-certificates` needed.
- In-cluster DNS: CoreDNS resolves `*.home.lab` to the Envoy Gateway via a `template` plugin that returns a
  proper CNAME chain (see `infra/ansible/roles/k8s_bootstrap/tasks/coredns-homelab-gateway.yaml`).

The **only** manual step is appending the OAuth block to `seahub_settings.py` (persists on the PVC; re-run if
the PVC is ever recreated). Get the client secret with
`sops -d kubernetes/apps/dex/overlays/dev/dex-config.secret.enc.yaml` (the `seafileHomelabK8s` entry):

```bash
kubectl -n seafile exec -it deploy/seafile -- sh -c "grep -q ENABLE_OAUTH /shared/seafile/conf/seahub_settings.py || cat >> /shared/seafile/conf/seahub_settings.py <<'PY'

import os as _os
# seahub's requests uses certifi, not the system store; point it at the mounted home.lab CA so Dex TLS verifies.
_os.environ.setdefault('REQUESTS_CA_BUNDLE', '/usr/local/share/ca-certificates/home-lab-ca.crt')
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
Users log in via the **Single Sign-On** link on the Seafile login page; accounts are keyed by email.

## Notes

- **Backing store:** MariaDB on a 5Gi PVC, Redis is ephemeral (cache only).
- **First boot** is slow (Seafile initializes the three databases). Watch `kubectl -n seafile logs deploy/seafile`.
- The chart references an `imagePullSecrets: regcred` that does not exist — harmless for the public
  Docker Hub images.
