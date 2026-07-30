# Pocket ID (homelab IdP)

Lightweight OIDC provider with **passkey-only** login. Replaces Authentik in the dev overlay.

## GitOps OIDC clients (Authentik blueprint equivalent)

Client definitions live in **`overlays/dev/oidc-clients.secret.yaml`** — same idea as `kubernetes/apps/authentik/overlays/dev/*-provider.secret.yaml`. Each entry sets:

- `id` / `secret` — must match Grafana, Headlamp, and Policy Reporter Helm values
- `callbackURLs` — use `${DOMAIN}` (Flux substitution)
- `pkceEnabled` — `true` for Grafana and Headlamp

The **`pocket-id-oidc-sync`** CronJob (every 15m) applies that manifest via Pocket ID’s API and writes bcrypt-hashed secrets into the SQLite DB. It uses `STATIC_API_KEY` from `pocket-id-env` (declarative admin API access).

Trigger a one-off sync after changing clients:

```bash
kubectl -n pocket-id create job --from=cronjob/pocket-id-oidc-sync pocket-id-oidc-sync-manual
kubectl -n pocket-id logs -f job/pocket-id-oidc-sync-manual
```

## First-time setup (after Flux deploy)

1. Open `https://pocket-id.${DOMAIN}/setup` — create admin account + **passkey** (required; not configurable via Git).
2. Register a second passkey as backup.
3. Wait for `pocket-id-oidc-sync` (or run the manual job above) so OIDC clients and the **`admin`** group (see `oidc-clients.secret.yaml` → `groups`) are applied.
4. Sign out of Headlamp and sign in again so the id_token includes `groups: ["admin"]` (required for cluster RBAC).
5. Re-run Ansible apiserver OIDC if K3s still points at Authentik (`make remote-k3s-bootstrap` or OIDC task).

## Adding a client

1. Add an entry to `oidc-clients.secret.yaml`.
2. Point the app’s Helm values / Secret at the same `client_id` and `secret`.
3. Reconcile Flux and run the manual sync job.

## Rollback to Authentik

Comment out `pocket-id` and uncomment `authentik` in `kubernetes/apps/overlays/dev/kustomization.yaml`, revert OAuth URLs in infrastructure manifests, and reconcile Flux.
