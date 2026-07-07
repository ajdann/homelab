# K3s

This homelab runs **K3s** as the Kubernetes distribution. The server is installed and configured via **Ansible** (`infra/ansible/` — `k8s-server.yaml`, `k8s-bootstrap.yaml`); workloads and GitOps live under `kubernetes/` (Flux, Kustomize).

Kubeconfig on the node: `/etc/rancher/k3s/k3s.yaml`. From your workstation: `make kubeconfig-tailscale` → `secrets/kubeconfig-tailscale`.

See the [root README](../../README.md) for bootstrap workflows and [AGENTS.md](../../AGENTS.md) for project layout.

---

**Note — OIDC on kube-apiserver:** Enabled so the API trusts **Dex**-issued JWTs that **Headlamp** uses as bearer tokens (avoids **401** after login). **Ansible** applies the `kube-apiserver-arg` OIDC flags via `/etc/rancher/k3s/config.yaml` (`k3s_apiserver_oidc.yaml`; vars in `group_vars/all.yaml`), including `--oidc-ca-file` for the local `home.lab` CA, then checks issuer/JWKS from the **node** and restarts K3s. Default issuer: `https://dex.${DOMAIN}` (i.e. `https://dex.home.lab`); the node resolves it via `/etc/hosts` → `127.0.0.1:443` (ServiceLB → Envoy Gateway). **Bindings for OIDC users** are in Flux with Headlamp (`clusterrole-headlamp-oidc-nodes.yaml`). More context: [docs/identity.md](../identity.md), [docs/headlamp/README.md](../headlamp/README.md).
