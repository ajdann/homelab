# Project MCP servers (homelab)

Cursor loads **only this project’s** MCP config from [`.cursor/mcp.json`](mcp.json). Nothing here goes in global `~/.cursor/mcp.json`.

**kubernetes**, **flux**, and **grafana** read secrets from [`.cursor/mcp.env`](mcp.env) (gitignored) via `envFile`.

After editing, reload: **Command Palette → Developer: Reload Window**, then check **Cursor Settings → MCP**.

## For AI agents

**Start here:** `make mcp-check` — reports what is missing (`[ok]` / `[fail]` / `[warn]`).

| `mcp-check` says | Agent action |
|------------------|--------------|
| kubeconfig missing / kubectl fails | Run **`make kubeconfig-tailscale`** |
| Grafana token empty | Run **`make grafana-mcp-token`** (Grafana pod must be up) |
| **uv** missing | **Tell user:** `winget install astral-sh.uv`, restart Cursor |
| **flux-operator-mcp** missing | **Tell user:** download to `.cursor/bin/` (see `.cursor/bin/README.md`) |
| node / kubectl / tailscale missing | **Tell user** install link or package name |

After fixing `.cursor/mcp.env` or kubeconfig, ask user to **reload Cursor** (Developer: Reload Window).

Full playbook: [`.cursor/rules/mcp-homelab.mdc`](rules/mcp-homelab.mdc).

## Servers

| Server | Purpose |
|--------|---------|
| **kubernetes** | Cluster inspection and changes via API (pods, logs, Helm releases, CRDs). `--disable-destructive` blocks deletes. |
| **flux** | Flux / Flux Operator GitOps (reconciliations, `FluxInstance`, sources, Kustomizations). Read-only + secret masking. |
| **github** | Issues, PRs, Actions — matches Flux `dev` branch workflow. |
| **context7** | Up-to-date docs for Kubernetes, Flux, Ansible, etc. |
| **grafana** | Dashboards, Prometheus queries, Loki logs (`mcp-grafana`, read-only `--disable-write`) |

## Grafana MCP

Uses the official [mcp-grafana](https://github.com/grafana/mcp-grafana) via **`uvx`** (install [uv](https://docs.astral.sh/uv/getting-started/installation/) — on Windows: `winget install astral-sh.uv`).

### 1. Grafana URL

Homelab Grafana is at **`https://grafana.<TAILSCALE_DOMAIN>`** (same `DOMAIN` as Flux, from `secrets/.env` → `TAILSCALE_DOMAIN`).

Example: if `TAILSCALE_DOMAIN=homelab.ts.net`, set:

```env
GRAFANA_URL=https://grafana.homelab.ts.net
```

**Without Tailscale ingress**, port-forward and use localhost:

```bash
kubectl --kubeconfig secrets/kubeconfig-tailscale port-forward -n monitoring svc/loki-stack-grafana 3000:80
```

```env
GRAFANA_URL=http://127.0.0.1:3000
```

### 2. Service account token (automated — recommended)

After Grafana install or PVC wipe, regenerate the MCP token with kubectl (no UI):

```bash
make grafana-mcp-token
```

This script:

1. Reads admin user/password from secret `loki-stack-grafana` (Helm defaults: `admin` / `admin`)
2. Port-forwards `svc/loki-stack-grafana` in `monitoring`
3. Creates service account **`cursor-mcp`** (Viewer) and a new token
4. Writes `GRAFANA_SERVICE_ACCOUNT_TOKEN` (and `GRAFANA_URL` from `secrets/.env` `TAILSCALE_DOMAIN`) into `.cursor/mcp.env`

Requires `secrets/kubeconfig-tailscale` and Grafana pod running. Reload Cursor after.

**AI agents:** if the token is missing or Grafana MCP returns 401, run **`make grafana-mcp-token`** — see [`.cursor/rules/mcp-grafana.mdc`](rules/mcp-grafana.mdc).

Manual fallback: Grafana UI → Service accounts → token → paste into `mcp.env`.

### 3. Verify

Ask the agent: “List Grafana datasources” or “Search dashboards”.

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

For local Vagrant intnet or remote node IP without Tailscale, edit `.cursor/mcp.env`:

```env
KUBECONFIG=D:/work/homelab/secrets/kubeconfig
```

### Prerequisites (Tailscale path)

1. Cluster bootstrapped; Tailscale operator running (`kubectl get pods -n tailscale`).
2. [README Tailscale section](../README.md#tailscale-setup): OAuth, HTTPS certs, ACL **grants** (`ip` + `app` in one entry).
3. Tailscale CLI logged in on the PC running Cursor / `make kubeconfig-tailscale`.

## Other prerequisites

1. **Node.js** — `npx` for kubernetes, github, context7.
2. **uv** — `uvx` for grafana (`winget install astral-sh.uv`).
3. **flux-operator-mcp** — binary under `.cursor/bin/` (see below).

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
| Grafana MCP failed | Install `uv`; set `GRAFANA_URL` + `GRAFANA_SERVICE_ACCOUNT_TOKEN` in `mcp.env` |
| Grafana 401 / connection | Token scopes; URL reachable on tailnet; try port-forward URL |

## Optional: Ansible MCP

[bsahane/mcp-ansible](https://github.com/bsahane/mcp-ansible) — macOS/Linux only; on Windows use terminal Ansible or WSL.
