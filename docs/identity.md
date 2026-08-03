# Identity & OIDC (Dex)

**Dex** is the single OIDC identity provider for the cluster (Pocket-ID and Authentik were retired). It is
deployed as an app (`kubernetes/apps/dex`) and served at `https://dex.${DOMAIN}` via the Envoy Gateway.

## Dex

| Aspect | Detail |
|--------|--------|
| Issuer | `https://dex.${DOMAIN}` (i.e. `https://dex.home.lab`) |
| Storage | sqlite (single replica) |
| Users | `staticPasswords` — `admin@homelab.local`, group `admin` (login in [../kubernetes/apps/dex/README.md](../kubernetes/apps/dex/README.md)) |
| Config | SOPS-encrypted `dex-config.secret.enc.yaml` — see [SOPS.md](SOPS.md) |

## Consumers

All in-cluster OIDC calls to `dex.${DOMAIN}` verify TLS against the local CA, injected centrally by
trust-manager + Kyverno (namespaces labelled `homelab.io/trust-ca=true` — see
[certificates.md](certificates.md#central-pod-ca-trust-trust-manager--kyverno--homelab-standard)). No app
uses skip-TLS or an internal HTTP shortcut anymore.

| App | Integration |
|-----|-------------|
| **Gitea** | `generic_oauth` (Dex) — auto-discovery over `https://dex.${DOMAIN}`; init + main containers trust the CA via the injected bundle. |
| **Grafana** | `generic_oauth` — `auth_url`/`token_url`/`api_url` all `https://dex.${DOMAIN}` (backend verifies TLS via injected CA). |
| **Headlamp** | OIDC UI login **and** kube-API access: the apiserver validates Headlamp's id_token (see apiserver OIDC below). Verifies Dex TLS via the injected CA (no `-oidc-skip-tls-verify`). |
| **Policy Reporter** | OIDC via `ui.openIDConnect.secretRef` → SOPS secret `policy-reporter-oidc` (clientId/secret/discoveryUrl); `skipTLS: "false"` (verifies via injected CA). |

Each app has a matching Dex `staticClient` (`headlampHomelabK8s`, `grafanaHomelabK8s`,
`policyReporterHomelabK8s`); client secrets are stored SOPS-encrypted and must match on both sides.

## kube-apiserver OIDC (Headlamp cluster login)

So the API server accepts Dex id_tokens as cluster credentials (Ansible `k3s_apiserver_oidc.yaml`):

- `--oidc-issuer-url=https://dex.${DOMAIN}`
- `--oidc-client-id=headlampHomelabK8s`, `--oidc-username-claim=email`, `--oidc-groups-claim=groups`
- `--oidc-ca-file=<local CA>` — trusts the `home.lab` CA for JWKS ([certificates.md](certificates.md))
- Node `/etc/hosts` maps `dex.home.lab` → `127.0.0.1:443` (ServiceLB → Envoy Gateway)

RBAC for the resulting user/group is GitOps-managed (`kubernetes/infrastructure/headlamp/base`).

## Reference

- How pods/browser/apiserver resolve `dex.home.lab`: [networking.md](networking.md#dns-resolution-three-separate-paths)
- Secret encryption workflow: [SOPS.md](SOPS.md)
