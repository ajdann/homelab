# Headlamp + Authentik

## What ties them together

- **Authentik** is the OIDC provider. Headlamp is registered as an OIDC client (issuer, client id, redirect URL).
- **Headlamp** signs users in through Authentik, then uses the returned **id_token** as the **Kubernetes API bearer token** for in-cluster calls (read-only server mode uses the user’s token, not a static admin kubeconfig).

So Authentik proves *who the user is*; the cluster decides *what they may do* via normal RBAC on the identities extracted from that JWT.

## Cluster side (K3s API)

The **kube-apiserver** must trust the same issuer and audience as Headlamp:

- **Ansible** (`infra/ansible/roles/k8s_bootstrap/tasks/k3s_apiserver_oidc.yaml`) writes K3s `kube-apiserver-arg` OIDC settings (issuer URL, client id, username claim, optional groups claim). Toggles and defaults live in `infra/ansible/group_vars/all.yaml` (`k3s_apiserver_oidc_*`, `headlamp_oidc_k8s_group`).
- The **node** must resolve the issuer host and reach JWKS (e.g. Tailscale MagicDNS on the host when using `*.ts.net` names).

Client id in Authentik, Headlamp’s OIDC secret, and `k3s_apiserver_oidc_client_id` should stay aligned (default app id: `headlampHomelabK8s`).

## RBAC

The API maps JWT **username** and **groups** to Kubernetes `User` / `Group` subjects. Bindings are GitOps-managed with Headlamp:

- `kubernetes/infrastructure/headlamp/base/clusterrole-headlamp-oidc-nodes.yaml` — `ClusterRoleBinding` to built-in **`view`** plus a small **`headlamp-oidc-nodes`** role (core `nodes` / `nodes/status`), for the OIDC group (default **`admin`**).

If you change the Authentik → Kubernetes group name, update `headlamp_oidc_k8s_group` and patch those bindings to match.

## Flux / secrets

- Helm release and namespace: `kubernetes/infrastructure/headlamp/`.
- OIDC env for the chart: `kubernetes/infrastructure/headlamp/overlays/dev/headlamp-oidc.secret.yaml` (and Authentik provider app under `kubernetes/apps/authentik/`).
