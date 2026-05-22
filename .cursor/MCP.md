# Project MCP servers (homelab)

Cursor loads **only this project’s** MCP config from [`.cursor/mcp.json`](mcp.json). Nothing here goes in global `~/.cursor/mcp.json`.

**kubernetes** and **flux** both read cluster credentials from [`.cursor/mcp.env`](mcp.env) (gitignored) via `envFile`.

After editing, reload: **Command Palette → Developer: Reload Window**, then check **Cursor Settings → MCP**.

## For AI agents

If **`secrets/kubeconfig-tailscale`** is missing, empty, or cluster commands fail with connection/TLS errors:

1. Run from repo root: **`make kubeconfig-tailscale`** (or `scripts/kubeconfig-tailscale.ps1` on Windows without make).
2. Verify: `kubectl --kubeconfig secrets/kubeconfig-tailscale get nodes`
3. Ask the user to reload Cursor MCP if tools still fail.

Do not substitute `secrets/kubeconfig` unless the user explicitly wants direct (non-Tailscale) API access. See [`.cursor/rules/mcp-kubeconfig.mdc`](rules/mcp-kubeconfig.mdc).

## Servers

| Server | Purpose |
|--------|---------|
| **kubernetes** | Cluster inspection and changes via API (pods, logs, Helm releases, CRDs). `--disable-destructive` blocks deletes. |
| **flux** | Flux / Flux Operator GitOps (reconciliations, `FluxInstance`, sources, Kustomizations). Read-only + secret masking. |
| **github** | Issues, PRs, Actions — matches Flux `dev` branch workflow. |
| **context7** | Up-to-date docs for Kubernetes, Flux, Ansible, etc. |

## Tailscale kubeconfig (kubernetes + flux)

Homelab API access over Tailscale uses the operator proxy (`https://tailscale-operator.<tailnet>.ts.net`), not the direct `secrets/kubeconfig` from Ansible (LAN / intnet / VM IP).

### 1. Generate the file

On a machine that is **on your tailnet** and has the **Tailscale CLI**:

```bash
make kubeconfig-tailscale
```

This writes **`secrets/kubeconfig-tailscale`** using:

```bash
tailscale configure kubeconfig tailscale-operator
```

(Override proxy hostname: `TAILSCALE_K8S_PROXY=my-cluster make kubeconfig-tailscale` if you use a custom `ProxyGroup` URL from `kubectl get proxygroup`.)

### 2. Point MCP at it

Copy the example and set your path:

```bash
cp .cursor/mcp.env.example .cursor/mcp.env
```

Default in `mcp.env`:

```env
KUBECONFIG=D:/work/homelab/secrets/kubeconfig-tailscale
```

Use your real repo path (forward slashes work on Windows for `kubectl`).

### 3. Verify (same file MCP uses)

```powershell
kubectl --kubeconfig D:/work/homelab/secrets/kubeconfig-tailscale get nodes
kubectl --kubeconfig D:/work/homelab/secrets/kubeconfig-tailscale get fluxinstance -n flux-system
```

Reload Cursor MCP after `mcp.env` or kubeconfig changes.

### Switching back to direct API

For local Vagrant intnet or cloud VM IP without Tailscale, edit `.cursor/mcp.env`:

```env
KUBECONFIG=D:/work/homelab/secrets/kubeconfig
```

### Prerequisites (Tailscale path)

1. Cluster bootstrapped; Tailscale operator running (`kubectl get pods -n tailscale`).
2. [README Tailscale section](../README.md#tailscale-setup): OAuth, HTTPS certs, ACL **grants** (`ip` + `app` in one entry).
3. Tailscale CLI logged in on the PC running Cursor / `make kubeconfig-tailscale`.

## Other prerequisites

1. **Node.js** — `npx` for kubernetes, github, context7.
2. **flux-operator-mcp** — binary under `.cursor/bin/` (see below).

## Install `flux-operator-mcp` (Windows)

1. [flux-operator releases](https://github.com/controlplaneio-fluxcd/flux-operator/releases)
2. Extract `flux-operator-mcp.exe` → `.cursor/bin/flux-operator-mcp.exe`
3. Reload Cursor MCP

## GitHub token

```powershell
[System.Environment]::SetEnvironmentVariable(
  'GITHUB_PERSONAL_ACCESS_TOKEN', 'ghp_...', 'User'
)
```

Restart Cursor. Scopes: `repo`, `read:org` if needed.

## Safety

- **kubernetes**: no deletes with `--disable-destructive`; patches/creates still allowed.
- **flux**: `--read-only` + `--mask-secrets`.
- Do not commit `mcp.env` or kubeconfig files.

## Troubleshooting

| Issue | Fix |
|-------|-----|
| TLS handshake timeout | README Tailscale troubleshooting (HTTPS certs, combined grant, stale operator device) |
| `kubeconfig-tailscale` empty / fails | Run `make kubeconfig-tailscale` while on tailnet; check `tailscale status` |
| MCP uses wrong cluster | Check `.cursor/mcp.env` `KUBECONFIG` path; reload window |
| Works in terminal, not MCP | MCP reads `mcp.env`, not your shell — align paths |
| Flux MCP not found | Install `.cursor/bin/flux-operator-mcp.exe` |

## Optional: Ansible MCP

[bsahane/mcp-ansible](https://github.com/bsahane/mcp-ansible) — macOS/Linux only; on Windows use terminal Ansible or WSL.
