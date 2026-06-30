# Bootstrap Cursor MCP prerequisites (mcp.env, flux-operator-mcp, kubeconfig, grafana token).
# Safe to re-run. Does not print secrets.
$ErrorActionPreference = 'Stop'
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$FluxVersion = '0.49.0'
$FluxZip = "flux-operator-mcp_${FluxVersion}_windows_amd64.zip"
$FluxUrl = "https://github.com/controlplaneio-fluxcd/flux-operator/releases/download/v${FluxVersion}/${FluxZip}"
$BinDir = Join-Path $RepoRoot '.cursor/bin'
$FluxExe = Join-Path $BinDir 'flux-operator-mcp.exe'
$McpEnv = Join-Path $RepoRoot '.cursor/mcp.env'
$Kubeconfig = Join-Path $RepoRoot 'secrets/kubeconfig-tailscale'

function Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }

Step "Ensure directories"
New-Item -ItemType Directory -Path (Join-Path $RepoRoot 'secrets') -Force | Out-Null
New-Item -ItemType Directory -Path $BinDir -Force | Out-Null

Step "Write .cursor/mcp.env"
$kubePath = ($Kubeconfig -replace '\\', '/')
$grafanaUrl = 'https://grafana.example.ts.net'
$envFile = Join-Path $RepoRoot 'secrets/.env'
if (Test-Path $envFile) {
    $line = Get-Content $envFile | Where-Object { $_ -match '^\s*TAILSCALE_DOMAIN\s*=' } | Select-Object -First 1
    if ($line -match '=\s*(.+)') {
        $domain = $Matches[1].Trim().Trim('"').Trim("'")
        if ($domain -and $domain -ne 'example.ts.net') {
            $grafanaUrl = "https://grafana.$domain"
        }
    }
}
if (-not (Test-Path $McpEnv)) {
    Copy-Item (Join-Path $RepoRoot '.cursor/mcp.env.example') $McpEnv
}
$lines = Get-Content $McpEnv
$out = foreach ($line in $lines) {
    if ($line -match '^\s*KUBECONFIG\s*=') { "KUBECONFIG=$kubePath" }
    elseif ($line -match '^\s*GRAFANA_URL\s*=') { "GRAFANA_URL=$grafanaUrl" }
    else { $line }
}
Set-Content -Path $McpEnv -Value $out -Encoding utf8
Write-Host "  KUBECONFIG=$kubePath"
Write-Host "  GRAFANA_URL=$grafanaUrl"

Step "Install flux-operator-mcp.exe"
if (Test-Path $FluxExe) {
    Write-Host "  Already present: $FluxExe"
} else {
    $tmp = Join-Path $env:TEMP "flux-operator-mcp-setup"
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $zipPath = Join-Path $tmp $FluxZip
    Write-Host "  Downloading $FluxUrl ..."
    Invoke-WebRequest -Uri $FluxUrl -OutFile $zipPath -UseBasicParsing
    Expand-Archive -Path $zipPath -DestinationPath $tmp -Force
    $found = Get-ChildItem -Path $tmp -Filter 'flux-operator-mcp.exe' -Recurse | Select-Object -First 1
    if (-not $found) { throw "flux-operator-mcp.exe not found in archive" }
    Copy-Item $found.FullName $FluxExe -Force
    Write-Host "  Installed: $FluxExe"
}

Step "Tailscale kubeconfig (kubernetes + flux MCP)"
if (-not (Get-Command tailscale -ErrorAction SilentlyContinue)) {
    Write-Warning "tailscale CLI not found - skip kubeconfig. Install Tailscale, then: make kubeconfig-tailscale"
} else {
    & (Join-Path $RepoRoot 'scripts/kubeconfig-tailscale.ps1')
}

Step "Grafana MCP token (optional server)"
if ((Test-Path $Kubeconfig) -and ((Get-Item $Kubeconfig).Length -gt 50)) {
    try {
        & (Join-Path $RepoRoot 'scripts/grafana-mcp-token.ps1')
    } catch {
        Write-Warning "grafana-mcp-token failed: $_"
        Write-Host "  Retry when Grafana is up: make grafana-mcp-token"
    }
} else {
    Write-Warning "No kubeconfig - skip grafana-mcp-token"
}

Step "Verify"
& (Join-Path $RepoRoot 'scripts/check-mcp-prereqs.ps1')
