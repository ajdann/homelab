# Dex (homelab OIDC trial)

Lightweight OIDC provider with **GitOps-friendly** config. Replaces Pocket ID for **Headlamp OIDC only**.

Dex has a **login UI** only (no admin dashboard). Config and credentials live in **SOPS-encrypted overlay secrets** — see [docs/SOPS.md](../../../docs/SOPS.md).

## Secrets (SOPS)

| What | Where |
|------|--------|
| Dex `dex-config` Secret | `overlays/dev/dex-config.secret.enc.yaml` |
| Headlamp OIDC (must match client id/secret) | `kubernetes/infrastructure/headlamp/overlays/dev/headlamp-oidc.secret.enc.yaml` |
| Age private key | `secrets/age.key` (gitignored) |

Edit: `sops kubernetes/apps/dex/overlays/dev/dex-config.secret.enc.yaml`

When rotating the Headlamp or Grafana OAuth client, update **both** Dex and the app encrypted secrets (`headlamp-oidc`, `grafana-oidc`).

## Exposure

Tailscale **Ingress** on `https://dex.${DOMAIN}`. Do not use Service `tailscale.com/expose` alone (HTTP-only → broken OIDC discovery).

**Storage:** SQLite PVC `dex-data` (signing keys survive restarts).

## Dev login

| Field | Value |
|-------|--------|
| URL | `https://dex.${DOMAIN}` |
| Email | `admin@homelab.local` |
| Password | `homelab` (change via SOPS → bcrypt hash in `staticPasswords`) |

RBAC: User `admin@homelab.local` in `kubernetes/infrastructure/headlamp/base/clusterrole-headlamp-oidc-nodes.yaml`.

## Troubleshooting

See [docs/SOPS.md](../../../docs/SOPS.md) and README history (401 JWKS / 403 RBAC).

## Rollback to Pocket ID

Comment out `dex`, uncomment `pocket-id` in `kubernetes/apps/overlays/dev/kustomization.yaml`; restore Headlamp issuer; set `oidc_idp_host: pocket-id` in Ansible.
