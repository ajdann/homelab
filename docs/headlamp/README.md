# Headlamp + Pocket ID

## What ties them together

- **Pocket ID** is the OIDC provider. Headlamp is registered as an OIDC client (issuer, client id, redirect URL).
- **Headlamp** signs users in through Pocket ID (passkey), then uses the returned **id_token** as the **Kubernetes API bearer token** for in-cluster calls (read-only server mode uses the user’s token, not a static admin kubeconfig).

So Pocket ID proves *who the user is*; the cluster decides *what they may do* via normal RBAC on the identities extracted from that JWT.

## Cluster side (K3s API)

The **kube-apiserver** must trust the same issuer and audience as Headlamp:

- **Ansible** (`infra/ansible/roles/k8s_bootstrap/tasks/k3s_apiserver_oidc.yaml`) writes K3s `kube-apiserver-arg` OIDC settings (issuer URL, client id, username claim, optional groups claim). Toggles and defaults live in `infra/ansible/group_vars/all.yaml` (`k3s_apiserver_oidc_*`, `headlamp_oidc_k8s_group`).
- Default issuer when `k3s_apiserver_oidc_issuer_url` is empty: `https://pocket-id.<TAILSCALE_DOMAIN>` (no trailing slash; must match Pocket ID discovery `issuer`).
- The **node** must resolve the issuer host and reach JWKS (e.g. Tailscale MagicDNS on the host when using `*.ts.net` names).

Client id in Pocket ID, Headlamp’s OIDC secret, and `k3s_apiserver_oidc_client_id` should stay aligned (default: `headlampHomelabK8s`).

## RBAC

The API maps JWT **username** and **groups** to Kubernetes `User` / `Group` subjects. Bindings are GitOps-managed with Headlamp:

- `kubernetes/infrastructure/headlamp/base/clusterrole-headlamp-oidc-nodes.yaml` — `ClusterRoleBinding` to built-in **`view`** plus a small **`headlamp-oidc-nodes`** role (core `nodes` / `nodes/status`), for the OIDC group (default **`admin`**).

Create a Pocket ID user group named **`admin`** and request the **`groups`** scope on the Headlamp OIDC client so the id_token includes `"groups": ["admin"]`.

## Flux / secrets

- Helm release and namespace: `kubernetes/infrastructure/headlamp/`.
- OIDC env for the chart: `kubernetes/infrastructure/headlamp/overlays/dev/headlamp-oidc.secret.yaml`.
- IdP app: `kubernetes/apps/pocket-id/` — see `README.md` for `/setup`, passkey, and OIDC client creation.

## Debugging

```bash
bash /vagrant/scripts/debugging/diag-headlamp-oidc.sh
bash /vagrant/scripts/debugging/check-pocket-id-oidc.sh
```
