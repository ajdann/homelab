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

Password login stays enabled so you can create the first admin, then log in with Dex ("Login with Dex").

## Secrets (SOPS)

| File | Secret | Purpose |
|------|--------|---------|
| `overlays/dev/immich-config.secret.enc.yaml` | `immich-config` | Runtime config incl. Dex OAuth client secret |
| `overlays/dev/immich-db.secret.enc.yaml` | `immich-db` | Postgres password (server `DB_PASSWORD` + `POSTGRES_PASSWORD`) |

Edit: `sops kubernetes/apps/immich/overlays/dev/immich-config.secret.enc.yaml`

## Notes

- **First start is heavy:** machine-learning downloads models (emptyDir cache — re-downloads on restart;
  switch `machine-learning.persistence.cache` to a PVC to persist).
- **Postgres** must stay on pg14 with VectorChord (do not swap the image major version without an Immich
  migration).
- Create the admin account at `https://immich.${DOMAIN}` on first load before enabling Dex-only login.
