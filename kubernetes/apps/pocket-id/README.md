# Pocket ID (homelab IdP)

Lightweight OIDC provider with **passkey-only** login. Replaces Authentik in the dev overlay.

## First-time setup (after Flux deploy)

1. Open `https://pocket-id.${DOMAIN}/setup` and create the admin account.
2. Register at least one **passkey** (add a second as backup).
3. Create user group **`admin`** (required for Headlamp + K3s apiserver OIDC RBAC).
4. Add your user to the `admin` group.
5. In **Settings → OIDC Clients**, create clients (enable **PKCE** for Grafana/Headlamp, **Unrestricted** or allow `admin` group):

| Client name | Callback URL | Client ID (keep in sync with Git) |
|-------------|--------------|-----------------------------------|
| Grafana | `https://grafana.${DOMAIN}/login/generic_oauth` | `grafanaHomelabK8s` |
| Headlamp | `https://headlamp.${DOMAIN}/oidc-callback` | `headlampHomelabK8s` |
| Policy Reporter | `https://policy-reporter.${DOMAIN}/callback` | `policyReporterHomelabK8s` |

6. Copy each client secret into the matching Helm values / Secret in Git if you rotate them from the dev defaults.

7. Re-run Ansible apiserver OIDC (or `make bootstrap`) so K3s trusts `https://pocket-id.${DOMAIN}/` as issuer.

## Rollback to Authentik

Comment out `pocket-id` and uncomment `authentik` in `kubernetes/apps/overlays/dev/kustomization.yaml`, revert OAuth URLs in infrastructure manifests, and reconcile Flux.
