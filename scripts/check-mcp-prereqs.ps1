# Report MCP prerequisites for Cursor homelab project (machine + repo secrets).
# Exit 0 if kubernetes+flux+grafana MCP should work; exit 1 if anything required is missing.
$ErrorActionPreference = 'Continue'
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$issues = 0

function Ok($msg) { Write-Host "[ok] $msg" -ForegroundColor Green }
function Warn($msg) { Write-Host "[warn] $msg" -ForegroundColor Yellow }
function Fail($msg) { Write-Host "[fail] $msg" -ForegroundColor Red; $script:issues++ }

Write-Host "MCP prerequisite check (homelab)" -ForegroundColor Cyan
Write-Host "Repo: $RepoRoot"
Write-Host ""

# --- Host tools ---
if (Get-Command node -ErrorAction SilentlyContinue) { Ok "node: $(node -v)" } else { Fail "node: not found (needed for kubernetes, github, context7 npx)" }
if (Get-Command npx -ErrorAction SilentlyContinue) { Ok "npx: available" } else { Fail "npx: not found" }
if (Get-Command kubectl -ErrorAction SilentlyContinue) { Ok "kubectl: available" } else { Fail "kubectl: not found (needed for kubeconfig + grafana token scripts)" }
if (Get-Command tailscale -ErrorAction SilentlyContinue) { Ok "tailscale: available" } else { Warn "tailscale: not found (needed for make kubeconfig-tailscale)" }
if (Get-Command uv -ErrorAction SilentlyContinue) { Ok "uv: $(uv --version 2>$null)" } elseif (Get-Command uvx -ErrorAction SilentlyContinue) { Ok "uvx: available" } else {
    Fail "uv/uvx: not found (needed for grafana MCP) - install: winget install astral-sh.uv"
}
if (Get-Command make -ErrorAction SilentlyContinue) { Ok "make: available" } else { Warn "make: not found - use scripts/*.ps1 directly" }

$fluxBin = Join-Path $RepoRoot '.cursor/bin/flux-operator-mcp.exe'
if (Test-Path $fluxBin) { Ok "flux-operator-mcp: $fluxBin" }
elseif (Get-Command flux-operator-mcp -ErrorAction SilentlyContinue) { Ok "flux-operator-mcp: on PATH" }
else {
    Fail "flux-operator-mcp: missing - run: make setup-mcp (or download to .cursor/bin/flux-operator-mcp.exe)"
}

# --- Repo config ---
$mcpJson = Join-Path $RepoRoot '.cursor/mcp.json'
if (Test-Path $mcpJson) { Ok ".cursor/mcp.json" } else { Fail ".cursor/mcp.json missing" }

$mcpEnv = Join-Path $RepoRoot '.cursor/mcp.env'
if (Test-Path $mcpEnv) { Ok ".cursor/mcp.env" } else { Fail ".cursor/mcp.env missing - run: make setup-mcp" }

$kubeconfig = Join-Path $RepoRoot 'secrets/kubeconfig-tailscale'
if (Test-Path $kubeconfig) {
    $len = (Get-Item $kubeconfig).Length
    if ($len -gt 50) {
        Ok "secrets/kubeconfig-tailscale ($len bytes)"
        if (Get-Command kubectl -ErrorAction SilentlyContinue) {
            $null = kubectl --kubeconfig $kubeconfig get nodes 2>&1
            if ($LASTEXITCODE -eq 0) { Ok "kubectl get nodes (tailscale kubeconfig)" }
            else { Fail "kubectl get nodes failed - run: make kubeconfig-tailscale" }
        }
    } else { Fail "secrets/kubeconfig-tailscale empty - run: make kubeconfig-tailscale" }
} else {
    Fail "secrets/kubeconfig-tailscale missing - run: make kubeconfig-tailscale"
}

$grafanaToken = $null
if (Test-Path $mcpEnv) {
    $content = Get-Content $mcpEnv -Raw
    if ($content -match 'GRAFANA_SERVICE_ACCOUNT_TOKEN\s*=\s*(\S+)') {
        $tok = $Matches[1].Trim()
        if ($tok.Length -gt 10 -and $tok -notmatch 'replace_me') { Ok "GRAFANA_SERVICE_ACCOUNT_TOKEN set in mcp.env"; $grafanaToken = $tok }
        else { Fail "GRAFANA_SERVICE_ACCOUNT_TOKEN empty - run: make grafana-mcp-token" }
    } else { Fail "GRAFANA_SERVICE_ACCOUNT_TOKEN not in mcp.env - run: make grafana-mcp-token" }
    if ($content -match 'GRAFANA_URL\s*=\s*https?://\S+' -and $content -notmatch 'grafana\.example\.') { Ok "GRAFANA_URL set in mcp.env" }
    else { Warn "GRAFANA_URL missing or placeholder in mcp.env" }
    if ($content -match 'KUBECONFIG\s*=\s*\S+') { Ok "KUBECONFIG set in mcp.env" }
    else { Fail "KUBECONFIG not set in mcp.env" }
}

# Validate against the endpoint the MCP client uses.
if ($grafanaToken -and $content -match '(?m)^\s*GRAFANA_URL\s*=\s*(https?://\S+)') {
    $grafanaUrl = $Matches[1]
    if ($grafanaUrl -match '^https://' -or $grafanaUrl -match '^http://(127\.0\.0\.1|localhost)(:\d+)?$') {
        $request = @{
            Uri = $grafanaUrl.TrimEnd('/') + '/api/org'
            Headers = @{ Authorization = "Bearer $grafanaToken" }
            UseBasicParsing = $true
            TimeoutSec = 10
            MaximumRedirection = 0
        }
        try {
            $null = Invoke-WebRequest @request
            Ok "Grafana token accepted (HTTP 200 /api/org)"
        } catch {
            $response = $_.Exception.Response
            if ($response -and [int]$response.StatusCode -in @(401,403)) {
                Fail "Grafana token rejected - run: make grafana-mcp-token, then reload Cursor"
            } else {
                Warn "Could not validate token at GRAFANA_URL"
            }
        }
    } else {
        Warn "Use HTTPS or a loopback Grafana URL for token validation"
    }
}

if ($env:GITHUB_PERSONAL_ACCESS_TOKEN) { Ok "GITHUB_PERSONAL_ACCESS_TOKEN (user env)" }
else { Warn "GITHUB_PERSONAL_ACCESS_TOKEN not set (github MCP optional)" }

Write-Host ""
if ($issues -eq 0) {
    Write-Host "All required MCP prerequisites OK. Reload Cursor (Developer: Reload Window) if you changed mcp.env." -ForegroundColor Green
    exit 0
}
Write-Host "$issues required item(s) missing. Run: make setup-mcp" -ForegroundColor Yellow
Write-Host "Manual installs: uv (winget install astral-sh.uv), tailscale client" -ForegroundColor Yellow
exit 1
