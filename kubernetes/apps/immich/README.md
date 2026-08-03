# Immich (homelab)

Self-hosted photo/video backup (Google Photos replacement). Deployed via the official Immich Helm chart
(`oci://ghcr.io/immich-app/immich-charts/immich` 0.12.0, appVersion v2.6.3) with:

- **immich-server** + **immich-machine-learning** + bundled **valkey** (Redis) — from the chart.
- **immich-postgres** (`postgres.yaml`) — the chart ships no DB; uses Immich's prebuilt VectorChord image.
- **immich-library** PVC (`library-pvc.yaml`) — media store, mounted at `/data`.

Exposed at `https://immich.${DOMAIN}` via the shared **Envoy Gateway** (`httproute.yaml`), with default-deny
Cilium network policies in `base/`.

## Dex OIDC (declarative)

OAuth is fully wired via `overlays/dev/immich-config.secret.enc.yaml` (SOPS), mounted at
`/config/immich-config.yaml` (`immich.existingConfiguration`). The `immichHomelabK8s` Dex static client and
CA trust (`NODE_EXTRA_CA_CERTS` → `immich-ca-trust`) are already set up. Redirect URIs registered in Dex:

- `https://immich.${DOMAIN}/auth/login`
- `https://immich.${DOMAIN}/user-settings`
- `app.immich:///oauth-callback` (mobile app)

`autoLaunch: true` sends the login page straight to Dex. **Password login is disabled** (`passwordLogin.enabled:
false`) — Dex is the only way in. The admin account's email is `admin@homelab.local`, matching the Dex static
user, so logging in via Dex grants admin (Immich maps OAuth logins to accounts by email). Break-glass if Dex
is unavailable: flip `passwordLogin.enabled` back to `true` in git (or `kubectl -n immich set env`
`deploy/immich-server`) and run `immich-admin reset-admin-password` in the immich-server pod.

## Admin bootstrap (no "first user" prompt)

Immich mandates exactly one local admin at first run and has **no env-based seeding**
(immich#22749). To avoid the interactive "you are the first user…" onboarding on a fresh cluster,
`base/bootstrap-job.yaml` runs once after install and calls `POST /api/auth/admin-sign-up` with the
credentials in `overlays/dev/immich-admin.secret.enc.yaml` (Secret `immich-admin`). It is idempotent —
"already has an admin" is treated as success — so it is safe to leave in place. Everyone else logs in via
Dex (`oauth.autoRegister`); this account is break-glass. Change it with
`sops kubernetes/apps/immich/overlays/dev/immich-admin.secret.plain.yaml` then re-encrypt to `.enc.yaml`.
Set `IMMICH_ALLOW_SETUP: 'false'` (server env) to lock the sign-up endpoint after bootstrap if desired.

## Secrets (SOPS)

| File | Secret | Purpose |
|------|--------|---------|
| `overlays/dev/immich-config.secret.enc.yaml` | `immich-config` | Runtime config incl. Dex OAuth client secret |
| `overlays/dev/immich-db.secret.enc.yaml` | `immich-db` | Postgres password (server `DB_PASSWORD` + `POSTGRES_PASSWORD`) |
| `overlays/dev/immich-admin.secret.enc.yaml` | `immich-admin` | Break-glass admin (email/name/password) for the bootstrap Job |

Edit: `sops kubernetes/apps/immich/overlays/dev/immich-config.secret.enc.yaml`

## Notes

- **First start is heavy:** machine-learning downloads models (emptyDir cache — re-downloads on restart;
  switch `machine-learning.persistence.cache` to a PVC to persist).
- **Postgres** must stay on pg14 with VectorChord (do not swap the image major version without an Immich
  migration).
- The admin account is created automatically by the bootstrap Job (see above); no manual first-run step.
