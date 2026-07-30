# Local MCP binaries

Place optional MCP executables here (not committed).

## flux-operator-mcp

Download from [flux-operator releases](https://github.com/controlplaneio-fluxcd/flux-operator/releases):

| OS | File |
|----|------|
| Windows | `flux-operator-mcp.exe` |
| Linux | `flux-operator-mcp` |
| macOS | `flux-operator-mcp` |

Then update `.cursor/mcp.json` `flux.command` if needed:

- Windows: `${workspaceFolder}/.cursor/bin/flux-operator-mcp.exe`
- Linux/macOS: `${workspaceFolder}/.cursor/bin/flux-operator-mcp`

Or install to system `PATH` and set `"command": "flux-operator-mcp"`.

## mcp-grafana (optional)

Grafana MCP normally runs via **`uvx mcp-grafana`** (see `.cursor/MCP.md`). If you prefer a binary, download from [mcp-grafana releases](https://github.com/grafana/mcp-grafana/releases) and change `mcp.json` `grafana.command` to the full path, with `args`: `["--disable-write"]`.
