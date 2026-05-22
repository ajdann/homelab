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
