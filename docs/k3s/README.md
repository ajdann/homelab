# K3s

This homelab runs **K3s** as the Kubernetes distribution. The server is installed and configured via **Ansible** (`infra/ansible/` — `k8s-server.yaml`, `k8s-bootstrap.yaml`); workloads and GitOps live under `kubernetes/` (Flux, Kustomize).

Kubeconfig on the node: `/etc/rancher/k3s/k3s.yaml`. From your workstation: `make kubeconfig-tailscale` → `secrets/kubeconfig-tailscale`.

See the [root README](../../README.md) for bootstrap workflows and [AGENTS.md](../../AGENTS.md) for project layout.

---

**Note — OIDC on kube-apiserver:** Enabled so the API trusts **Pocket ID**-issued JWTs that **Headlamp** uses as bearer tokens (avoids **401** after login). **Ansible** applies the `kube-apiserver-arg` OIDC flags via `/etc/rancher/k3s/config.yaml` (`k3s_apiserver_oidc.yaml`; vars in `group_vars/all.yaml`, legacy `.env` still respected), checks issuer/JWKS from the **node**, restarts K3s, and runs only light **cleanup** for old mistaken RBAC objects. Default issuer: `https://pocket-id.<TAILSCALE_DOMAIN>/`. **Bindings for OIDC users** are in Flux with Headlamp (`clusterrole-headlamp-oidc-nodes.yaml`). More context: `docs/headlamp/README.md`.
