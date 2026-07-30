# Tailscale

The operator needs OAuth credentials; Ansible creates the Kubernetes secret from `secrets/.env`.

## 1. OAuth client

- https://login.tailscale.com/admin/settings/oauth
- Scopes: **Devices → Read**, **Auth Keys → Write**
- Copy Client ID and Secret into `secrets/.env`

## 2. HTTPS certificates

- https://login.tailscale.com/admin/dns → **HTTPS Certificates** → Enable  
- Required for the Kubernetes API proxy TLS

## 3. ACL tags and grants

In https://login.tailscale.com/admin/acls/file:

```json
"tagOwners": {
  "tag:k8s-operator": ["autogroup:admin"],
  "tag:k8s":          ["autogroup:admin"]
}
```

```json
"grants": [
  {
    "src": ["autogroup:admin"],
    "dst": ["tag:k8s-operator"],
    "ip":  ["tcp:443"],
    "app": {
      "tailscale.com/cap/kubernetes": [{
        "impersonate": { "groups": ["system:masters"] }
      }]
    }
  }
]
```

Combine `ip` and `app` in **one grant** — split grants cause TLS handshake failures.

API impersonation RBAC: `kubernetes/infrastructure/tailscale/base/rbac.yaml`

## 4. kubectl

```bash
make kubeconfig-tailscale
kubectl --kubeconfig secrets/kubeconfig-tailscale get nodes
```

## Troubleshooting

| Symptom | Check |
|---------|--------|
| TLS handshake timeout | HTTPS certs enabled; combined grant; delete stale `tailscale-operator` device in admin console |
| Headlamp 401 after login | apiserver OIDC must trust Dex (`dex.home.lab`) + node resolves it — [headlamp/README.md](headlamp/README.md), [identity.md](identity.md) |
| Cursor MCP fails | `make setup-mcp` → `make mcp-check` — [.cursor/MCP.md](../.cursor/MCP.md) |
