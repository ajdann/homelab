# Headlamp + Dex OIDC

## What ties them together

- **Dex** is the OIDC provider (`https://dex.${DOMAIN}`). Headlamp is registered as a Dex `staticClient`.
- **Headlamp** signs users in through Dex, then uses the returned **id_token** as the **Kubernetes API
  bearer token** for in-cluster calls (the user's token, not a static admin kubeconfig).

So Dex proves *who the user is*; the cluster decides *what they may do* via RBAC on the identities in that JWT.

See [../identity.md](../identity.md) for the full OIDC picture and [../certificates.md](../certificates.md)
for the local-CA trust.

## Cluster side (K3s API)

The **kube-apiserver** must trust the same issuer and client as Headlamp
(`infra/ansible/roles/k8s_bootstrap/tasks/k3s_apiserver_oidc.yaml`; vars in `group_vars/all.yaml`):

- Issuer (derived from `app_domain` when `k3s_apiserver_oidc_issuer_url` is empty): `https://dex.${DOMAIN}`
  (i.e. `https://dex.home.lab`) — must match Dex discovery `issuer`.
- `--oidc-ca-file` trusts the local `home.lab` CA so the apiserver can fetch JWKS.
- The **node** resolves `dex.home.lab` via `/etc/hosts` → `127.0.0.1:443` (ServiceLB → Envoy Gateway).
- Client id stays aligned across Dex, Headlamp's secret, and `k3s_apiserver_oidc_client_id`
  (default `headlampHomelabK8s`).

## RBAC

The API maps JWT **username** (`email`) and **groups** to Kubernetes subjects. Bindings are GitOps-managed:

- `kubernetes/infrastructure/headlamp/base/clusterrole-headlamp-oidc-nodes.yaml` — binds the OIDC group
  (default **`admin`**) to built-in **`view`** plus a small **`headlamp-oidc-nodes`** role (`nodes`).

The Dex user `admin@homelab.local` has group `admin` (Dex `staticPasswords`), and the Headlamp client
requests the `groups` scope.

## Flux / secrets

- Helm release + namespace: `kubernetes/infrastructure/headlamp/`.
- OIDC config (SOPS): `kubernetes/infrastructure/headlamp/overlays/dev/headlamp-oidc.secret.enc.yaml`.
- In-cluster TLS: Headlamp uses `-oidc-skip-tls-verify` for the local-CA-fronted `dex.home.lab`
  (chart postRenderer) — see [../certificates.md](../certificates.md).
- IdP app: `kubernetes/apps/dex/` (login: `admin@homelab.local`, see its `README.md`).
