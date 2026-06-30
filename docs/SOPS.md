# SOPS + Age secrets (homelab)

Encrypted secrets live **next to each app** under `overlays/dev/*.secret.enc.yaml`. Flux decrypts at reconcile time using Age private key `flux-system/sops-age`.

## Prerequisites

- [age](https://github.com/FiloSottile/age)
- [sops](https://github.com/getsops/sops)

## One-time setup

```bash
make sops-setup              # secrets/age.key + .sops.yaml
make sops-sync-age           # existing cluster: push key to flux-system/sops-age
```

**Back up `secrets/age.key`**. Losing it requires re-encrypting all `*.secret.enc.yaml` files.

## Layout

```text
kubernetes/apps/dex/overlays/dev/
  dex-config.secret.enc.yaml      # in Git (encrypted)
  dex-config.secret.plain.yaml    # gitignored — local edit template

kubernetes/infrastructure/headlamp/overlays/dev/
  headlamp-oidc.secret.enc.yaml
  headlamp-oidc.secret.plain.yaml
```

HelmReleases and Deployments stay in `base/`; only **Secret manifests** are SOPS-encrypted in overlays.

**Dex + Headlamp:** `OIDC_CLIENT_ID` / `OIDC_CLIENT_SECRET` must match in both encrypted files (Dex `staticClients` and Headlamp env). Rotate both when changing the client secret.

## Edit secrets

**Preferred** — edit encrypted file in place:

```bash
export SOPS_AGE_KEY_FILE=secrets/age.key   # Windows: set env var
sops kubernetes/apps/dex/overlays/dev/dex-config.secret.enc.yaml
sops kubernetes/infrastructure/headlamp/overlays/dev/headlamp-oidc.secret.enc.yaml
```

**Alternative** — edit gitignored `*.secret.plain.yaml`, then:

```bash
make sops-encrypt-overlays
# or one file:
bash scripts/sops-encrypt-one.sh kubernetes/apps/dex/overlays/dev/dex-config.secret.plain.yaml
```

## Adding secrets for another app

1. Add `kubernetes/apps/<app>/overlays/dev/<name>.secret.plain.yaml`
2. `make sops-encrypt-overlays` (or encrypt-one)
3. Reference `<name>.secret.enc.yaml` in overlay `kustomization.yaml`
4. Commit only `*.secret.enc.yaml`

For **HelmRelease inline values** (e.g. Authentik Postgres password), prefer either:

- Small colocated `*.secret.enc.yaml` + Helm `valuesFrom` / chart `existingSecret`, or
- SOPS rule for `encrypted_regex: ^(password|secret)$` on overlay HelmRelease patches (future)

## Flux flow

1. Git contains `*.secret.enc.yaml` in app overlays (included via normal kustomize tree)
2. `homelab` Kustomization: `decryption.provider: sops`, `secretRef: sops-age`
3. Ansible or `make sops-sync-age` creates `flux-system/sops-age` from `secrets/age.key`
4. `${DOMAIN}` still substituted from `flux-substitutions` (non-secret)

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Flux `decryption failed` | `make sops-sync-age`; key must match `.sops.yaml` |
| Gitleaks flags SOPS file | Only `ENC[...]` ciphertext should be allowlisted; use `*.secret.enc.yaml` naming |
| `no matching creation rules` | Run sops from repo root; paths must end in `.secret.enc.yaml` |
| Headlamp 401 after secret change | Client id/secret mismatch between Dex and Headlamp files |
