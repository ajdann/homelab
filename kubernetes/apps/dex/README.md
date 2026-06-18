# Dex (homelab OIDC trial)

Lightweight OIDC provider with **GitOps-friendly** config (`staticClients` + `staticPasswords` in a Secret). Replaces Pocket ID for Headlamp OIDC trial.

## Exposure

Tailscale **Ingress** (`ingressClassName: tailscale`) — same as Headlamp/Pocket ID. The operator terminates HTTPS on `https://dex.${DOMAIN}`. Do not use `tailscale.com/expose` on the Service alone; that is L3/HTTP-only and breaks HTTPS OIDC discovery.

**Storage:** SQLite on PVC (`dex-data`) so OIDC signing keys survive pod restarts. In-memory storage rotates keys on every restart and breaks existing Headlamp sessions (K3s: `failed to verify id token signature` → 401).

## Dev login

| Field | Value |
|-------|--------|
| URL | `https://dex.${DOMAIN}` |
| Email | `admin@homelab.local` |
| Password | `homelab` |

User is in group **`admin`** (required for Headlamp → K3s apiserver RBAC). RBAC also binds User `-a1b2c3d4-e5f6-7890-abcd-ef1234567890` (Dex `userID` + K3s `oidc-username-prefix=-`) in `kubernetes/infrastructure/headlamp/base/clusterrole-headlamp-oidc-nodes.yaml`. Update those bindings if you change `userID` here.

## Headlamp

Client `headlampHomelabK8s` is defined in `overlays/dev/dex-config.secret.yaml`. Must match `kubernetes/infrastructure/headlamp/overlays/dev/headlamp-oidc.secret.yaml`.

After changing clients or passwords, Reloader restarts the Dex pod.

## Regenerate password hash

```bash
python3 -c "import bcrypt; print(bcrypt.hashpw(b'YOUR_PASSWORD', bcrypt.gensalt(rounds=10)).decode())"
```

Update `staticPasswords[].hash` in `dex-config.secret.yaml`.

## Rollback to Pocket ID

Comment out `dex` and uncomment `pocket-id` in `kubernetes/apps/overlays/dev/kustomization.yaml`, restore Headlamp issuer to Pocket ID, set `oidc_idp_host: pocket-id` in Ansible `group_vars/all.yaml`.
