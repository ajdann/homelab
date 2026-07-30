# Write secrets/kubeconfig-tailscale for kubectl/MCP via Tailscale API server proxy.
# Requires: tailscale CLI, machine on tailnet, operator running in cluster.
# See README.md "Access the Cluster via Tailscale" and .cursor/MCP.md

$ErrorActionPreference = 'Stop'
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$Dest = Join-Path $RepoRoot 'secrets/kubeconfig-tailscale'
$Proxy = if ($env:TAILSCALE_K8S_PROXY) { $env:TAILSCALE_K8S_PROXY } else { 'tailscale-operator' }

$SecretsDir = Split-Path $Dest -Parent
if (-not (Test-Path $SecretsDir)) {
    New-Item -ItemType Directory -Path $SecretsDir -Force | Out-Null
}

# Empty file so tailscale configure kubeconfig honours KUBECONFIG (see tailscale#11604).
New-Item -ItemType File -Path $Dest -Force | Out-Null
$env:KUBECONFIG = $Dest

Write-Host "Writing Tailscale kubeconfig to $Dest (proxy: $Proxy) ..."
& tailscale configure kubeconfig $Proxy
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Verify: kubectl --kubeconfig `"$Dest`" get nodes"
& kubectl --kubeconfig $Dest get nodes
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Done. MCP kubernetes/flux use secrets/kubeconfig-tailscale"
